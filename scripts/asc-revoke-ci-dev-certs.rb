# Revokes the Apple Development certificates that earlier TestFlight runs made.
#
# testflight.yml signs the archive automatically through the App Store Connect API key.
# The runner is new every time and holds no private key, so each run makes a fresh
# Apple Development certificate ("Created via API"), and none is ever removed. Once the
# team reaches Apple's limit, the archive fails with "Your account has reached the
# maximum number of certificates" (run 49538034355, 15 December 2026, exit code 65).
# This runs before the archive and revokes those certificates, so the run can make its
# own.
#
# It touches only development certificates whose name says "Created via API": never a
# distribution certificate, and never one made in Xcode or on the web. A development
# certificate signs nothing that ships: the export re-signs for the App Store with
# Apple's cloud-managed distribution certificate, so builds already uploaded, TestFlight
# and the App Store are unaffected.
#
# Usage: ruby asc-revoke-ci-dev-certs.rb KEY_PATH KEY_ID ISSUER_ID
# Ruby's standard library only (net/http, openssl, json).

require "base64"
require "json"
require "net/http"
require "openssl"
require "uri"

key_path, key_id, issuer_id = ARGV
abort "usage: #{$PROGRAM_NAME} KEY_PATH KEY_ID ISSUER_ID" unless key_path && key_id && issuer_id

def b64url(data)
  Base64.urlsafe_encode64(data).delete("=")
end

# An ES256 JSON Web Token for the App Store Connect API (valid 10 minutes).
def token(key_path, key_id, issuer_id)
  key = OpenSSL::PKey.read(File.read(key_path))
  now = Time.now.to_i
  header = { alg: "ES256", kid: key_id, typ: "JWT" }
  payload = { iss: issuer_id, iat: now, exp: now + 600, aud: "appstoreconnect-v1" }
  input = "#{b64url(header.to_json)}.#{b64url(payload.to_json)}"
  der = key.dsa_sign_asn1(OpenSSL::Digest::SHA256.digest(input))
  # JWS wants r and s as two 32-byte big-endian numbers, not DER.
  raw = OpenSSL::ASN1.decode(der).value.map { |n| n.value.to_s(2).rjust(32, "\x00") }.join
  "#{input}.#{b64url(raw)}"
end

JWT = token(key_path, key_id, issuer_id)

def request(method, url)
  uri = URI(url)
  req = method.new(uri)
  req["Authorization"] = "Bearer #{JWT}"
  Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
end

DEVELOPMENT = %w[DEVELOPMENT IOS_DEVELOPMENT].freeze

certificates = []
url = "https://api.appstoreconnect.apple.com/v1/certificates?limit=200"
while url
  res = request(Net::HTTP::Get, url)
  abort "Listing certificates failed: HTTP #{res.code} #{res.body}" unless res.is_a?(Net::HTTPSuccess)
  body = JSON.parse(res.body)
  certificates.concat(body["data"])
  url = body.dig("links", "next")
end

puts "#{certificates.size} certificates on the team:"
certificates.each do |c|
  a = c["attributes"]
  puts "  #{a['certificateType']}  #{a['displayName'] || a['name']}  (expires #{a['expirationDate']})"
end

stale = certificates.select do |c|
  a = c["attributes"]
  DEVELOPMENT.include?(a["certificateType"]) &&
    "#{a['name']} #{a['displayName']}".include?("Created via API")
end

if stale.empty?
  puts "No development certificates made by earlier runs."
  exit 0
end

failed = 0
stale.each do |c|
  a = c["attributes"]
  res = request(Net::HTTP::Delete, "https://api.appstoreconnect.apple.com/v1/certificates/#{c['id']}")
  if res.is_a?(Net::HTTPSuccess)
    puts "Revoked #{a['certificateType']} #{a['serialNumber']} (#{a['displayName'] || a['name']})"
  else
    failed += 1
    puts "::warning::Could not revoke #{a['serialNumber']}: HTTP #{res.code} #{res.body}"
  end
end
exit(failed.zero? ? 0 : 1)
