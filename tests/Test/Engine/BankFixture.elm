module Test.Engine.BankFixture exposing (json)

{-| A trimmed-down slice of the real Delores/Bank.json -- 5 real objects
(wallClock/flyerHolder/bankRope/triggerTest/bankTellerSpot, one of each
ObjectKind except a second Default, copied verbatim), 1 of the real 5
lights, and shortened (but still real-prefix, not fabricated) walkbox
polygons -- not the full 44-object file, so this fixture is quick
to adjust by hand if Bank.json's own shape ever changes, while still
exercising Engine.Scene.codec against genuinely real data.

**This changes what Test.Engine.Scene's real-file describe block actually
proves**: counts that used to describe the complete file (44 objects,
13/12/1/18 by kind, 18 objects with animations/28 entries total) now
describe this trimmed slice instead (5 objects, 2/1/1/1 by kind, 3 objects
with animations/5 entries total) -- see that describe block's own updated
wording. Layers/size/scaling stay the real, complete ones (small
enough not to bother trimming).

-}


json : String
json =
    """{
    "ambientLight": "#a18993ff",
    "background": ["background"],
    "name": "Bank",
    "pixelScale": 4,
    "sheet": "Bank",
    "layers": [
        {
            "names": ["near_foreground"],
            "parallax": 1.35,
            "zOrder": -2
        },
        {
            "names": ["foreground"],
            "parallax": 1.2,
            "zOrder": -1
        },
        {
            "names": ["sky"],
            "parallax": 0.25,
            "zOrder": 2
        },
        {
            "names": ["hills"],
            "parallax": 0.75,
            "zOrder": 1
        }
    ],
    "lights": [
        {
            "id": 0,
            "position": {
                "x": 64,
                "y": 67
            },
            "color": "#fffc91",
            "innerRadius": 41,
            "outerRadius": 60
        }
    ],
    "objects": [
        {
            "name": "wallClock",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Back",
            "zOrder": 142,
            "animations": [
                {
                    "name": "closed",
                    "frames": [
                        "bank_clock3",
                        "bank_clock2",
                        "bank_clock1"
                    ]
                },
                {
                    "name": "open",
                    "frames": [
                        "bank_clock1",
                        "bank_clock2",
                        "bank_clock3"
                    ]
                }
            ],
            "hotspot": {
                "x": -14,
                "y": -12,
                "width": 27,
                "height": 25
            },
            "position": {
                "x": 218,
                "y": 149
            },
            "usePosition": {
                "x": -4,
                "y": -79
            },
            "usepos2": [
                9,
                -90
            ]
        },
        {
            "name": "flyerHolder",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Back",
            "zOrder": 118,
            "animations": [
                {
                    "name": "full",
                    "frames": [
                        "flyer_holder_full"
                    ]
                },
                {
                    "name": "gone",
                    "frames": []
                }
            ],
            "hotspot": {
                "x": -9,
                "y": -10,
                "width": 17,
                "height": 21
            },
            "position": {
                "x": 219,
                "y": 122
            },
            "usePosition": {
                "x": -5,
                "y": -52
            },
            "usepos2": [
                8,
                -63
            ]
        },
        {
            "name": "bankRope",
            "kind": "Prop",
            "zOrder": 62,
            "animations": [
                {
                    "name": "default",
                    "frames": [
                        "bank_rope"
                    ]
                }
            ],
            "position": {
                "x": 271,
                "y": 120
            }
        },
        {
            "name": "triggerTest",
            "kind": "Trigger",
            "useDirection": "Front",
            "zOrder": 90,
            "hotspot": {
                "x": 127,
                "y": -33,
                "width": 107,
                "height": 18
            },
            "position": {
                "x": 160,
                "y": 90
            },
            "usePosition": {
                "x": 185,
                "y": -30
            }
        },
        {
            "name": "bankTellerSpot",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 306,
                "y": 84
            }
        }
    ],
    "size": {
        "x": 624,
        "y": 180
    },
    "scaling": [
        "1.2@0",
        "1.0@58",
        ".85@78"
    ],
    "walkboxes": [
        {
            "polygon": [{"x": 266, "y": 75}, {"x": 363, "y": 75}]
        },
        {
            "polygon": [{"x": 274, "y": 86}, {"x": 373, "y": 86}]
        },
        {
            "polygon": [{"x": 169, "y": 58}, {"x": 381, "y": 58}]
        }
    ]
}
"""
