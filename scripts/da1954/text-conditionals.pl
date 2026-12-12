# Counts the data files' own conditionals on rubrica/rubricis/communi (SetupString.pl's vero())
# whose result differs between 'Rubrics 1960 - 1960' and 'Divino Afflatu - 1954'.
# Run from data/divinum-officium/web/www/horas: perl .../text-conditionals.pl Latin Latin-Bea English Ordinarium
use strict; use warnings; use utf8; use open qw(:std :utf8);
use File::Find;
my @v=("Rubrics 1960 - 1960","Divino Afflatu - 1954");
my %pred=(tridentina=>sub{$_[0]=~/Trident/},monastica=>sub{$_[0]=~/Monastic/},innovata=>sub{$_[0]=~/2020 USA|NewCal/i},innovatis=>sub{$_[0]=~/2020 USA|NewCal/i},'summorum pontificum'=>sub{$_[0]=~/194[2-9]]|195[45]|196/});
my %cnt; my %ex; my $files=0; my %fileshit;
sub ev{ my($c,$ver)=@_; for my $alt (split /\baut\b/,$c){ my $neg=0; my $ok=1; for (split /\b(et|nisi)\b/,$alt){ if(/^\s*nisi\s*$/){$neg=1;next} next if /^\s*(et)\s*$/; s/^\s+|\s+$//g; s/\s+/ /g; my($s,$p)=split / /,$_,2; ($p,$s)=($s,'') unless defined $p; return undef unless lc($s)=~/^(rubrica|rubricis|communi)$/; my $f=$pred{lc $p}||sub{$_[0]=~/$p/i}; my $r=$f->($ver)?1:0; if(!($r xor $neg)){$ok=0;last} } return 1 if $ok } return 0 }
find(sub{ return unless /\.txt$/; my $f=$File::Find::name; open my $fh,"<:utf8",$_ or return; local $/; my $t=<$fh>; $files++;
 while($t=~/\(\s*((?:sed|vero|atque|attamen|si|deinde)\s+)*([^()\n]*?\b(?:rubrica|rubricis|communi)\b[^()\n]*?)\s*\)/g){ my $c=$2; $c=~s/\s*\b(dicitur|dicuntur|omittitur|omittuntur|semper|loco.*|hic versus.*|hoc versus.*|hi versus.*|hæc versus.*|haec versus.*)\s*$//; my $a=ev($c,$v[0]); my $b=ev($c,$v[1]); next unless defined $a && defined $b; if($a!=$b){$cnt{$c}++; $fileshit{$f}=1} }
}, @ARGV);
printf "%5d  %s\n",$cnt{$_},$_ for sort {$cnt{$b}<=>$cnt{$a}} keys %cnt;
print "files scanned $files, files with a differing condition: ".scalar(keys %fileshit)."\n";
