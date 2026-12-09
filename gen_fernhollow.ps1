Remove-Item Alias:R -Force -ErrorAction SilentlyContinue
$rng = [System.Random]::new(11)
function Rnd($a,$b){ return $a + ($b-$a)*$rng.NextDouble() }
function Pt($x,$y){ return ,@([int][math]::Round($x),[int][math]::Round($y)) }
function Clamp($v){ return [math]::Max(8,[math]::Min(2040,$v)) }
function DistSeg($px,$py,$ax,$ay,$bx,$by){
  $dx=$bx-$ax; $dy=$by-$ay; $l=$dx*$dx+$dy*$dy
  $t=0; if($l -gt 0){ $t=(($px-$ax)*$dx+($py-$ay)*$dy)/$l; $t=[math]::Max(0,[math]::Min(1,$t)) }
  $cx=$ax+$t*$dx; $cy=$ay+$t*$dy
  return [math]::Sqrt(($px-$cx)*($px-$cx)+($py-$cy)*($py-$cy))
}
function DistLine($px,$py,$line){
  $m=99999
  for($i=0;$i -lt $line.Count-1;$i++){
    $d=DistSeg $px $py $line[$i][0] $line[$i][1] $line[$i+1][0] $line[$i+1][1]
    if($d -lt $m){$m=$d}
  }
  return $m
}
function Ellipse($cx,$cy,$rx,$ry,$n,$jit){
  $pts=@()
  for($i=0;$i -lt $n;$i++){
    $a=2*[math]::PI*$i/$n
    $j=1+(Rnd (-$jit) $jit)
    $pts += ,(Pt (Clamp($cx+$rx*$j*[math]::Cos($a))) (Clamp($cy+$ry*$j*[math]::Sin($a))))
  }
  return ,$pts
}
function Band($line,$hw){
  # polygon around a polyline: left side forward, right side back
  $Lf=@(); $Rr=@()
  for($i=0;$i -lt $line.Count;$i++){
    $i0=[math]::Max(0,$i-1); $i1=[math]::Min($line.Count-1,$i+1)
    $dx=$line[$i1][0]-$line[$i0][0]; $dy=$line[$i1][1]-$line[$i0][1]
    $l=[math]::Sqrt($dx*$dx+$dy*$dy); $nx=-$dy/$l; $ny=$dx/$l
    $Lf += ,(Pt (Clamp($line[$i][0]+$nx*$hw)) (Clamp($line[$i][1]+$ny*$hw)))
    $Rr += ,(Pt (Clamp($line[$i][0]-$nx*$hw)) (Clamp($line[$i][1]-$ny*$hw)))
  }
  [array]::Reverse($Rr)
  return ,($Lf+$Rr)
}
function Smooth($ctrl,$sub){
  # Catmull-Rom through control points
  $out=@()
  for($i=0;$i -lt $ctrl.Count-1;$i++){
    $p0=$ctrl[[math]::Max(0,$i-1)]; $p1=$ctrl[$i]; $p2=$ctrl[$i+1]; $p3=$ctrl[[math]::Min($ctrl.Count-1,$i+2)]
    for($k=0;$k -lt $sub;$k++){
      $t=$k/$sub; $t2=$t*$t; $t3=$t2*$t
      $x=0.5*((2*$p1[0])+(-$p0[0]+$p2[0])*$t+(2*$p0[0]-5*$p1[0]+4*$p2[0]-$p3[0])*$t2+(-$p0[0]+3*$p1[0]-3*$p2[0]+$p3[0])*$t3)
      $y=0.5*((2*$p1[1])+(-$p0[1]+$p2[1])*$t+(2*$p0[1]-5*$p1[1]+4*$p2[1]-$p3[1])*$t2+(-$p0[1]+3*$p1[1]-3*$p2[1]+$p3[1])*$t3)
      $out += ,@($x,$y)
    }
  }
  $out += ,@($ctrl[-1][0],$ctrl[-1][1])
  return ,$out
}

$polys=@(); $props=@(); $npcs=@(); $animals=@()

# ---- ground: darker undergrowth patches (background is light grass)
$dark=@(@(150,150,260,200),@(560,200,230,150),@(120,1050,150,260),@(100,1600,220,300),@(150,1950,260,120),
        @(1900,300,220,260),@(1920,800,160,260),@(1930,1300,150,260),@(1900,1800,200,240),@(1000,1950,260,100),
        @(1000,1000,170,120),@(1500,620,180,120),@(700,520,150,100))
foreach($d in $dark){ $polys += [ordered]@{type="grass_dark";points=(Ellipse $d[0] $d[1] $d[2] $d[3] 14 0.18)} }

# ---- main dirt trail (S-curves), then exit branch
$trail = Smooth @(@(0,900),@(260,830),@(560,770),@(860,740),@(1160,780),@(1400,880),@(1500,1060),@(1440,1260),@(1380,1440),@(1360,1620),@(1460,1800),@(1580,1930),@(1620,2040)) 5
$trailPts=@($trail)
$polys += [ordered]@{type="dirt";points=(Band $trailPts 56)}
# wider overlapping patches at bends and the entrance
$polys += [ordered]@{type="dirt";points=(Ellipse 60 900 110 150 12 0.05)}
$polys += [ordered]@{type="dirt";points=(Ellipse 1470 1000 110 90 12 0.08)}
$polys += [ordered]@{type="dirt";points=(Ellipse 1380 1520 100 110 12 0.08)}
$polys += [ordered]@{type="dirt";points=(Ellipse 1610 2000 120 60 12 0.05)}
# second branch looping back left from the right bend
$branch = Smooth @(@(1440,1260),@(1260,1330),@(1120,1260),@(1000,1200)) 4
$polys += [ordered]@{type="dirt";points=(Band @($branch) 40)}

# ---- sandy patch
$polys += [ordered]@{type="sand";points=(Ellipse 1130 650 68 42 12 0.06)}

# ---- rocky ridges (stone_rough)
$r1 = @(Smooth @(@(430,10),@(330,170),@(190,330),@(60,480),@(10,590)) 4)
$polys += [ordered]@{type="stone_rough";points=(Band $r1 46)}
$r2 = @(Smooth @(@(1050,10),@(1130,250),@(1400,440),@(1760,480),@(1960,350),@(2040,240)) 4)
$polys += [ordered]@{type="stone_rough";points=(Band $r2 46)}
# bottom-left ring with gap on top
$cx=700;$cy=1560
$ring=@()
for($d=-65;$d -le 245;$d+=10){ $a=$d*[math]::PI/180; $ring += ,(Pt ($cx+460*[math]::Cos($a)) ($cy+400*[math]::Sin($a))) }
for($d=245;$d -ge -65;$d-=10){ $a=$d*[math]::PI/180; $ring += ,(Pt ($cx+370*[math]::Cos($a)) ($cy+320*[math]::Sin($a))) }
$polys += [ordered]@{type="stone_rough";points=$ring}
$ringLine=@(); for($d=-65;$d -le 245;$d+=10){ $a=$d*[math]::PI/180; $ringLine += ,@(($cx+415*[math]::Cos($a)),($cy+360*[math]::Sin($a))) }

# ---- raised plateaus (level 2)
$hill = Ellipse 700 1560 280 220 16 0.0
$polys += [ordered]@{type="grass";level=2;points=$hill}
$polys += [ordered]@{type="grass_dark";level=2;points=(Ellipse 640 1600 90 60 10 0.1)}
$plat = @((Pt 1300 40),(Pt 1700 30),(Pt 1980 60),(Pt 1990 230),(Pt 1860 330),(Pt 1750 345),(Pt 1450 345),(Pt 1320 220))
$polys += [ordered]@{type="grass";level=2;points=$plat}
$polys += [ordered]@{type="grass_dark";level=2;points=(Ellipse 1650 160 150 70 12 0.1)}

# ---- destination (trail exit, bottom right)
$polys += [ordered]@{type="destination";bounties=$true;points=@((Pt 1530 1990),(Pt 1710 1990),(Pt 1710 2040),(Pt 1530 2040))}

$stairs=@(
  [ordered]@{pos=@(700,1385);rot=3.14;level=1;to=2;width=56;depth=80},
  [ordered]@{pos=@(1700,362);rot=0;level=1;to=2;width=56;depth=80}
)

# ---- props helpers
$seed=100
function AddProp($t,$x,$y,$sc,$lvl,$loot){
  $script:seed++
  $o=[ordered]@{type=$t;pos=@([int]$x,[int]$y);scale=[math]::Round($sc,2);rot=[math]::Round((Rnd 0 6.28),2);seed=$script:seed}
  if($lvl -eq 2){$o["level"]=2}
  if($loot){$o["loot"]=$loot}
  $script:props += $o
}
function InHill($x,$y){ return ((($x-700)/330)*(($x-700)/330)+(($y-1560)/270)*(($y-1560)/270)) -lt 1 }
function Cluster($cx,$cy,$rad,$nTrees,$nBush){
  $placed=0; $tries=0
  while($placed -lt ($nTrees+$nBush) -and $tries -lt 600){
    $tries++
    $a=Rnd 0 6.28; $r=$rad*[math]::Sqrt($rng.NextDouble())
    $x=$cx+$r*[math]::Cos($a); $y=$cy+$r*[math]::Sin($a)
    if($x -lt 30 -or $x -gt 2018 -or $y -lt 30 -or $y -gt 2018){continue}
    if((DistLine $x $y $trailPts) -lt 110){continue}
    if((DistLine $x $y $script:ringLine) -lt 100 -and $y -gt 1100){continue}
    if(InHill $x $y){continue}
    if((DistLine $x $y $script:r2) -lt 40 -and $y -lt 500){}
    $t= if($placed -lt $nTrees){"tree"}else{"bush"}
    $sc= if($t -eq "tree"){Rnd 0.9 1.3}else{Rnd 0.8 1.2}
    AddProp $t $x $y $sc 1 $null
    $placed++
  }
}
# clusters (centre x, y, radius, trees, bushes)
Cluster 130 120 150 5 3
Cluster 560 230 140 4 3
Cluster 300 460 110 3 2
Cluster 70 1500 160 5 3
Cluster 70 1900 150 4 3
Cluster 1900 650 150 5 3
Cluster 1950 1000 150 5 3
Cluster 1900 1400 150 5 3
Cluster 1900 1820 150 4 3
Cluster 1000 1000 120 2 2
Cluster 700 520 100 2 3
Cluster 1500 640 100 2 2
Cluster 1000 1930 140 3 2
Cluster 300 1100 110 3 2
Cluster 1700 1100 110 2 3
Cluster 1250 1500 80 1 2

# ridge boulders
$bk=@("boulder_tan","rock","boulder_tan_cluster","rock","boulder_tan_slab")
$ri=0
foreach($ln in @($r1,$r2,$ringLine)){
  for($i=0;$i -lt $ln.Count;$i+=2){
    $x=$ln[$i][0]+(Rnd -20 20); $y=$ln[$i][1]+(Rnd -20 20)
    if($x -lt 20 -or $x -gt 2028 -or $y -lt 20 -or $y -gt 2028){continue}
    if((DistLine $x $y $trailPts) -lt 90){continue}
    AddProp $bk[$ri % $bk.Count] $x $y (Rnd 0.9 1.2) 1 $null
    $ri++
  }
}
# rocks near the trail
AddProp "rock" 1024 1120 1.0 1 $null
AddProp "rock" 1890 1500 0.9 1 $null
AddProp "boulder_tan_cluster" 760 640 1.0 1 $null
AddProp "rock" 1300 1180 0.8 1 $null
# plateau dressing (level 2)
AddProp "bush" 620 1500 1.0 2 $null
AddProp "bush" 790 1560 1.0 2 $null
AddProp "bush" 680 1650 1.1 2 $null
AddProp "bush" 560 1580 0.9 2 $null
AddProp "crate" 740 1480 1.0 2 "potion"
AddProp "tree" 1450 130 1.2 2 $null
AddProp "tree" 1900 140 1.1 2 $null
AddProp "bush" 1580 230 1.0 2 $null
AddProp "bush" 1810 250 1.0 2 $null
AddProp "bush" 1380 100 1.0 2 $null
AddProp "barrel" 1700 120 1.0 2 "gold"
AddProp "crate" 1520 90 1.0 2 "food"
$xp=[ordered]@{type="xp";pos=@(1750,200);scale=1.0;rot=0;seed=900;xp=50;level=2}; $props += $xp
$xp2=[ordered]@{type="xp";pos=@(700,1560);scale=1.0;rot=0;seed=901;xp=40;level=2}; $props += $xp2
# ground loot + torches none; supply crates near trail
AddProp "crate" 1060 880 1.0 1 "food"
AddProp "barrel" 1520 1330 1.0 1 "water"

# ---- NPCs (Medium)
function Patrol($x,$y,$r){ return ,@(@([int]($x-$r),[int]($y-$r)),@([int]($x+$r),[int]($y-$r)),@([int]($x+$r),[int]($y+$r)),@([int]($x-$r),[int]($y+$r))) }
$npcs += [ordered]@{name="Trail Bandit";pos=@(900,690);weapon="pistol";loot="gold";disposition="hostile";patrol=@();head=1;guard=$true;guard_dir=180}
$npcs += [ordered]@{name="Ridge Lookout";pos=@(1560,520);weapon="pistol";loot="food";disposition="hostile";patrol=(Patrol 1560 520 60);head=2}
$npcs += [ordered]@{name="Bend Raider";pos=@(1560,1120);weapon="shotgun";loot="gold";disposition="hostile";patrol=@();head=3;guard=$true;guard_dir=90}
$npcs += [ordered]@{name="Hill Scout";pos=@(1100,1340);weapon="pistol";loot="potion";disposition="hostile";patrol=(Patrol 1100 1360 70);head=4}
$npcs += [ordered]@{name="Dutch Harlan";pos=@(1500,1800);weapon="shotgun";loot="gold";disposition="hostile";patrol=@();head=5;hp=55;xp=40;bounty=$true;guard=$true;guard_dir=120}
$npcs += [ordered]@{name="Road Guard";pos=@(1330,1700);weapon="shotgun";loot="gold";disposition="hostile";patrol=(Patrol 1250 1720 60);head=0}

# ---- animals
function An($sp,$x,$y,$disp,$hp,$xpv,$act,$spd,$dmin,$dmax,$agg,$col){
  $o=[ordered]@{species=$sp;pos=@($x,$y);disposition=$disp;hp=$hp;xp=$xpv;actions=$act;speed=$spd;dmg_min=$dmin;dmg_max=$dmax;aggro=$agg}
  if($col){$o["color"]=$col}
  $o["facing"]=0;$o["stay"]=$false;$o["saddle"]=$false;$o["scale"]=1.0;$o["patrol"]=@()
  return $o
}
$animals += An "boar" 450 600 "hostile" 45 22 1 5 6 12 5.0 $null
$animals += An "boar" 1780 1250 "hostile" 45 22 1 5 6 12 5.0 $null
$animals += An "snake" 1180 1050 "hostile" 8 4 1 3 4 8 2.0 "green"
$animals += An "snake" 400 1250 "hostile" 8 4 1 3 4 8 2.0 "brown"
$animals += An "snake" 1000 1750 "hostile" 8 4 1 3 4 8 2.0 "orange"
$animals += An "deer" 250 1700 "flee" 25 12 1 6 3 7 4.0 $null
$animals += An "deer" 1700 300 "flee" 25 12 1 6 3 7 4.0 $null

$map=[ordered]@{
  version=2; theme="fantasy"; size=@(2048,2048); ambient="9ea3b8"; background="grass"
  spawn=@(90,880)
  polygons=$polys; walls=@(); props=$props; lights=@(); npcs=$npcs; animals=$animals; openings=@(); roofs=@(); stairs=$stairs
}
$json = $map | ConvertTo-Json -Depth 12
$json = [regex]::Replace($json,'(?m)^((?:    )+)',{ param($m) "`t" * ($m.Groups[1].Value.Length/4) })
[System.IO.File]::WriteAllText("$PWD\maps\FernHollow.json",$json,[System.Text.UTF8Encoding]::new($false))
"props: $($props.Count) polys: $($polys.Count) npcs: $($npcs.Count)"



