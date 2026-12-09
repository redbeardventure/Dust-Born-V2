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
$tr = Smooth @(@(0,900),@(260,830),@(560,770)) 3; "count " + $tr.Count; "t0 " + ($tr[0] | ConvertTo-Json -Compress); "t1 " + ($tr[1] | ConvertTo-Json -Compress); $tp=@($tr); "tp0 " + ($tp[0] | ConvertTo-Json -Compress) + " cnt " + $tp.Count
