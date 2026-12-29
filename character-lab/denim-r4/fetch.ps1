$root='https://raw.githubusercontent.com/makehumancommunity/makehuman/a8bc2d54ff0ac92e78ff71431b1023eda42bf482'
$dest=Join-Path $PSScriptRoot 'source'
New-Item -ItemType Directory -Force $dest | Out-Null
foreach ($file in '3dobjs/base.obj','targets/macrodetails/caucasian-male-young.target','targets/macrodetails/universal-male-young-maxmuscle-averageweight.target','rigs/default.mhskel','rigs/default_weights.mhw') {
    Invoke-WebRequest "$root/makehuman/data/$file" -OutFile (Join-Path $dest (Split-Path $file -Leaf))
}
Invoke-WebRequest "$root/LICENSE.md" -OutFile (Join-Path $dest 'LICENSE.md')


$root='https://raw.githubusercontent.com/makehumancommunity/makehuman/a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data/targets'
foreach($t in 'head/head-age-incr head/head-square chin/chin-width-incr chin/chin-cleft-incr chin/chin-prominent-incr eyebrows/eyebrows-trans-forward eyebrows/eyebrows-trans-down cheek/l-cheek-bones-incr cheek/r-cheek-bones-incr torso/torso-vshape-incr torso/torso-muscle-pectoral-incr torso/torso-muscle-dorsi-incr nose/nose-scale-depth-incr nose/nose-trans-forward nose/nose-width2-decr nose/nose-point-width-decr nose/nose-nostrils-width-decr mouth/mouth-upperlip-volume-incr mouth/mouth-lowerlip-volume-incr mouth/mouth-scale-horiz-decr mouth/mouth-trans-down mouth/mouth-cupidsbow-width-incr forehead/forehead-scale-vert-decr chin/chin-height-incr head/head-scale-depth-decr head/head-scale-vert-decr head/head-oval forehead/forehead-trans-backward nose/nose-trans-backward nose/nose-scale-depth-decr nose/nose-point-width-incr'.Split(' ')){Invoke-WebRequest "$root/$t.target" -OutFile ("$dest/"+(Split-Path $t -Leaf)+'.target') -ErrorAction Stop}
