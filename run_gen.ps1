$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Add-Type -TypeDefinition ([System.IO.File]::ReadAllText("$root\gen_fernhollow.cs"))
$out = "$root\maps\FernHollow.json"
$json = [FernGen]::Build()
[System.IO.File]::WriteAllText($out, $json, (New-Object System.Text.UTF8Encoding($false)))
$j = $json | ConvertFrom-Json
"polys=$($j.polygons.Count) walls=$($j.walls.Count) props=$($j.props.Count) npcs=$($j.npcs.Count) animals=$($j.animals.Count) stairs=$($j.stairs.Count)"
