param([string]$Report)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$frames=@{}
$outcomes=@()
function Assert-Change($what,$actual,$minimum) {
  Write-Host "$what $actual (minimum $minimum)"
  if ($actual -lt $minimum) { throw "No measurable $what" }
}
function Compare-Patch($first, $second, $x,$y,$width,$height, $threshold=65) {
  $a=$frames[$first]; $b=$frames[$second]
  $sx=$a.Width/840; $sy=$a.Height/752
  $changed=0
  for ($i=[int]($sx*$x);$i -lt ($x+$width)*$sx; $i++) {
    for ($j=[int]($sy*$y);$j -lt ($y+$height)*$sy; $j++) {
      $p=$a.GetPixel($i,$j)
      $q=$b.GetPixel($i,$j)
      $delta=[Math]::Abs($p.R-$q.R)+[Math]::Abs($p.G-$q.G)+[Math]::Abs($p.B-$q.B)
      if ($delta -ge $threshold) { $changed++ }
    }
  }
  $changed
}
try {
  foreach ($p in 'idle','a','p','chord','move','press','drag','release','note-mouse','note-first','note-fast','note-last','note-rest') {
    $frames[$p]=[System.Drawing.Bitmap]::new("$Report/$p.png")
  }
  $states=Get-Content "$Report/checkpoints.json" -Raw | ConvertFrom-Json
  if (-not ($states[1].textA -and $states[2].textP -and $states[3].chord -and $states[3].aDown -and $states[3].pDown)) { throw 'Keyboard did not reach foreground target' }
  if (-not ($states[4].mouseMoves -ge 2 -and $states[5].button -and $states[6].dragMoves -gt 0 -and -not $states[7].button)) { throw 'Incomplete mouse interaction' }
  Assert-Change 'A paw' (Compare-Patch idle a 640 548 98 116) 18
  Assert-Change 'P paw' (Compare-Patch idle p 300 555 86 140) 18
  Assert-Change 'A in chord' (Compare-Patch idle chord 640 548 98 116) 18
  Assert-Change 'P in chord' (Compare-Patch idle chord 300 555 86 140) 18
  Assert-Change 'face follows different keys' (Compare-Patch a p 288 55 360 230) 65
  Assert-Change 'mouse reach' (Compare-Patch idle move 76 563 108 126) 18
  Assert-Change 'button down at mouse' (Compare-Patch move press 80 592 104 90 25) 2
  Assert-Change 'moving the mouse while dragging' (Compare-Patch press drag 30 547 160 173) 35
  Assert-Change 'button up at mouse' (Compare-Patch drag release 44 598 116 96 25) 2
  Assert-Change 'Notepad mouse' (Compare-Patch idle note-mouse 76 563 108 126) 16
  Assert-Change 'Notepad first key after mouse' (Compare-Patch idle note-first 640 548 98 116) 18
  Assert-Change 'Notepad during rapid typing' (Compare-Patch idle note-fast 300 531 436 162) 60
  Assert-Change 'Notepad returns to resting paws' (Compare-Patch note-fast note-rest 300 531 436 162) 60
  Write-Host 'PASS: distinct foreground process received keys, chord, mouse and drag. KeyDog changed in all corresponding screen regions.'
} finally {
  foreach ($f in $frames.Values) { $f.Dispose() }
}
