module Test.Engine.SpriteSheetFixture exposing (json)

{-| The real, complete SpriteSheets/Bank.json content, embedded verbatim
(via a script that read the file directly, not hand-copied) so
Test.Engine.SpriteSheet can prove Engine.SpriteSheet.codec actually
decodes a real TexturePacker atlas, not just a hand-written shape.
-}


json : String
json =
    """{"frames": {

"animal_figurine":
{
\t"frame": {"x":1247,"y":298,"w":12,"h":9},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":12,"h":9},
\t"sourceSize": {"w":12,"h":9}
},
"astar_blue":
{
\t"frame": {"x":630,"y":305,"w":1,"h":1},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":1,"h":1},
\t"sourceSize": {"w":1,"h":1}
},
"astar_cross1":
{
\t"frame": {"x":616,"y":305,"w":3,"h":3},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":3,"h":3},
\t"sourceSize": {"w":3,"h":3}
},
"astar_cross2":
{
\t"frame": {"x":623,"y":305,"w":3,"h":3},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":3,"h":3},
\t"sourceSize": {"w":3,"h":3}
},
"astar_cross3":
{
\t"frame": {"x":1204,"y":302,"w":5,"h":5},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":5,"h":5},
\t"sourceSize": {"w":5,"h":5}
},
"astar_white":
{
\t"frame": {"x":635,"y":305,"w":1,"h":1},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":1,"h":1},
\t"sourceSize": {"w":1,"h":1}
},
"background":
{
\t"frame": {"x":3,"y":3,"w":624,"h":180},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":624,"h":180},
\t"sourceSize": {"w":624,"h":180}
},
"bank_clock1":
{
\t"frame": {"x":1492,"y":209,"w":28,"h":29},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":1,"w":28,"h":29},
\t"sourceSize": {"w":32,"h":32}
},
"bank_clock2":
{
\t"frame": {"x":1307,"y":279,"w":28,"h":30},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":1,"w":28,"h":30},
\t"sourceSize": {"w":32,"h":32}
},
"bank_clock3":
{
\t"frame": {"x":1339,"y":279,"w":30,"h":29},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":1,"y":1,"w":30,"h":29},
\t"sourceSize": {"w":32,"h":32}
},
"bank_rope":
{
\t"frame": {"x":404,"y":187,"w":194,"h":121},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":194,"h":121},
\t"sourceSize": {"w":194,"h":121}
},
"chair":
{
\t"frame": {"x":1356,"y":209,"w":66,"h":61},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":66,"h":61},
\t"sourceSize": {"w":66,"h":61}
},
"desk":
{
\t"frame": {"x":1132,"y":135,"w":96,"h":40},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":96,"h":40},
\t"sourceSize": {"w":96,"h":40}
},
"desk_chair":
{
\t"frame": {"x":1426,"y":209,"w":32,"h":51},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":32,"h":51},
\t"sourceSize": {"w":32,"h":51}
},
"desk_clipping":
{
\t"frame": {"x":1429,"y":264,"w":38,"h":38},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":38,"h":38},
\t"sourceSize": {"w":38,"h":38}
},
"door_closed":
{
\t"frame": {"x":1155,"y":179,"w":34,"h":107},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":2,"w":34,"h":107},
\t"sourceSize": {"w":40,"h":110}
},
"door_open":
{
\t"frame": {"x":1269,"y":209,"w":34,"h":100},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":2,"w":34,"h":100},
\t"sourceSize": {"w":40,"h":110}
},
"door_opening1":
{
\t"frame": {"x":1193,"y":179,"w":34,"h":104},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":2,"w":34,"h":104},
\t"sourceSize": {"w":40,"h":110}
},
"door_opening2":
{
\t"frame": {"x":1231,"y":179,"w":34,"h":101},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":3,"y":2,"w":34,"h":101},
\t"sourceSize": {"w":40,"h":110}
},
"fire_1":
{
\t"frame": {"x":1498,"y":242,"w":23,"h":29},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":8,"y":15,"w":23,"h":29},
\t"sourceSize": {"w":37,"h":55}
},
"fire_2":
{
\t"frame": {"x":1401,"y":274,"w":24,"h":32},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":8,"y":12,"w":24,"h":32},
\t"sourceSize": {"w":37,"h":55}
},
"fire_3":
{
\t"frame": {"x":1373,"y":274,"w":24,"h":35},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":8,"y":9,"w":24,"h":35},
\t"sourceSize": {"w":37,"h":55}
},
"fire_4":
{
\t"frame": {"x":1471,"y":264,"w":23,"h":38},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":9,"y":6,"w":23,"h":38},
\t"sourceSize": {"w":37,"h":55}
},
"flyer_holder_full":
{
\t"frame": {"x":1155,"y":290,"w":12,"h":14},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":2,"y":0,"w":12,"h":14},
\t"sourceSize": {"w":16,"h":21}
},
"foreground":
{
\t"frame": {"x":631,"y":3,"w":497,"h":180},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":68,"y":0,"w":497,"h":180},
\t"sourceSize": {"w":686,"h":180}
},
"guest_chair":
{
\t"frame": {"x":1462,"y":209,"w":26,"h":51},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":26,"h":51},
\t"sourceSize": {"w":26,"h":51}
},
"hills":
{
\t"frame": {"x":602,"y":187,"w":549,"h":114},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":0,"y":15,"w":549,"h":114},
\t"sourceSize": {"w":549,"h":180}
},
"key":
{
\t"frame": {"x":1237,"y":298,"w":6,"h":11},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":6,"h":11},
\t"sourceSize": {"w":6,"h":11}
},
"near_foreground":
{
\t"frame": {"x":1269,"y":135,"w":402,"h":70},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":0,"y":110,"w":402,"h":70},
\t"sourceSize": {"w":732,"h":180}
},
"phone_receiver_off":
{
\t"frame": {"x":1204,"y":287,"w":29,"h":11},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":0,"y":5,"w":29,"h":11},
\t"sourceSize": {"w":29,"h":16}
},
"phone_receiver_on":
{
\t"frame": {"x":1171,"y":290,"w":29,"h":13},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":0,"y":3,"w":29,"h":13},
\t"sourceSize": {"w":29,"h":16}
},
"sky":
{
\t"frame": {"x":3,"y":187,"w":397,"h":122},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":0,"y":5,"w":397,"h":122},
\t"sourceSize": {"w":397,"h":180}
},
"strange_device":
{
\t"frame": {"x":602,"y":305,"w":10,"h":4},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":10,"h":4},
\t"sourceSize": {"w":10,"h":4}
},
"teller":
{
\t"frame": {"x":1132,"y":3,"w":539,"h":128},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":539,"h":128},
\t"sourceSize": {"w":539,"h":128}
},
"tent_note":
{
\t"frame": {"x":1237,"y":284,"w":14,"h":10},
\t"rotated": false,
\t"trimmed": false,
\t"spriteSourceSize": {"x":0,"y":0,"w":14,"h":10},
\t"sourceSize": {"w":14,"h":10}
},
"trash_can_off":
{
\t"frame": {"x":1232,"y":135,"w":29,"h":38},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":16,"y":37,"w":29,"h":38},
\t"sourceSize": {"w":61,"h":75}
},
"trash_can_on":
{
\t"frame": {"x":1307,"y":209,"w":45,"h":66},
\t"rotated": false,
\t"trimmed": true,
\t"spriteSourceSize": {"x":8,"y":8,"w":45,"h":66},
\t"sourceSize": {"w":61,"h":75}
}},
"meta": {
\t"app": "https://www.codeandweb.com/texturepacker",
\t"version": "1.0",
\t"image": "Bank.png",
\t"format": "RGBA8888",
\t"size": {"w":1674,"h":312},
\t"scale": "1",
\t"smartupdate": "$TexturePacker:SmartUpdate:33016311e806cd5a966ebde13c21d093:c9564dde3e97ce95d9ae019fe57f19aa:5c5ae9d5367facb5ac8c63aef4800a1e$"
}
}
"""
