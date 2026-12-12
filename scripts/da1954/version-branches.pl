# Lists every $version test in DO's Perl whose result differs between
# 'Rubrics 1960 - 1960' and 'Divino Afflatu - 1954' (2.0 Beta 1, M1; docs/rubrics-da1954.md).
# Build tooling only. Run from data/divinum-officium/web/cgi-bin:
#   perl ../../../../scripts/da1954/version-branches.pl horas/*.pl horas/specials/*.pl DivinumOfficium/*.pm > branches.txt
# The second argument pass, version-table.pl, turns its output into the table in the doc.
use strict; use warnings;
my @v=("Rubrics 1960 - 1960","Divino Afflatu - 1954");
my ($tot,$diff)=(0,0);
for my $f (@ARGV){ open my $fh,'<',$f or die; my $n=0;
 while(my $l=<$fh>){ $n++; next if $l=~/^\s*#/;
  my $any=0; my @res;
  while($l=~/\$version\s*([=!])~\s*(?:m?\/((?:[^\/\\]|\\.)*)\/([imsx]*)|m\{([^}]*)\}([imsx]*))/g){
    my ($op,$re,$mod)=($1, defined $2?$2:$4, defined $3?$3:$5); $tot++;
    my @r; for my $s (@v){ my $ok = $mod=~/i/ ? ($s=~/$re/i) : ($s=~/$re/); $ok=!$ok if $op eq '!'; push @r,$ok?1:0 }
    if($r[0]!=$r[1]){ $any=1; push @res,"$op~/$re/$mod => 1960:$r[0] DA:$r[1]" }
  }
  while($l=~/\$version\s*(eq|ne)\s*['"]([^'"]*)['"]/g){ $tot++; my $a=($v[0] eq $2); my $b=($v[1] eq $2); if($1 eq 'ne'){$a=!$a;$b=!$b} if(($a?1:0)!=($b?1:0)){$any=1;push @res,"$1 $2"} }
  if($any){ $diff++; $l=~s/^\s+//; chomp $l; printf "%s:%d: %s\n    [%s]\n",$f,$n,substr($l,0,160),join('; ',@res) }
 }}
print STDERR "tests $tot, differing lines $diff\n";
