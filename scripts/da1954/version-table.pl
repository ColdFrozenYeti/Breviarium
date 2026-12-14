# Turns version-branches.pl's output into the Markdown table of docs/rubrics-da1954.md,
# naming the sub each line is in. monastic.pl is left out (Monastic versions only).
# Run from data/divinum-officium/web/cgi-bin: perl .../version-table.pl branches.txt
use strict; use warnings;
my %subs;
sub encl { my($f,$n)=@_; unless($subs{$f}){ open my $h,'<',$f; my $i=0; my @s; while(<$h>){$i++; push @s,[$i,$1] if /^sub\s+(\w+)/} $subs{$f}=\@s } my $name='(top level)'; for(@{$subs{$f}}){ last if $_->[0]>$n; $name=$_->[1] } $name }
open my $in,'<',$ARGV[0]; my @l=<$in>;
print "| Place | Function | Test | 1960 | 1954 |\n|---|---|---|---|---|\n";
for(my $i=0;$i<@l;$i+=2){ my($f,$n,$code)= $l[$i]=~/^(\S+?):(\d+): (.*)$/ or next; next if $f=~/monastic/; my $r=$l[$i+1]; $r=~s/^\s*\[|\]\s*$//g;
 my @t; while($r=~/([=!]~\/.*?\/[a-z]*|(?:eq|ne) [^;]*) => 1960:(\d) DA:(\d)/g){ push @t,[$1,$2,$3] }
 for my $t (@t){ my $tst=$t->[0]; $tst=~s/\|/\\|/g; my $p=$f; $p=~s/^horas\///; printf "| `%s:%d` | `%s` | `\$version %s` | %s | %s |\n",$p,$n,encl("$f",$n),$tst,$t->[1]?'true':'false',$t->[2]?'true':'false' }
}
