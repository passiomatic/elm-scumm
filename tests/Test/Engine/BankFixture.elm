module Test.Engine.BankFixture exposing (json)


{-| A trimmed-down slice of the real src/Game/Bank.json -- 5 real objects
(wallClock/flyerHolder/bankRope/triggerTest/bankTellerSpot, one of each
ObjectKind except a second Default, copied verbatim), 1 of the real 5
lights, and shortened (but still real-prefix, not fabricated) walkbox
polygon strings -- not the full 44-object file, so this fixture is quick
to adjust by hand if Bank.json's own shape ever changes, while still
exercising Engine.Scene.codec against genuinely real data.

**This changes what Test.Engine.Scene's real-file describe block actually
proves**: counts that used to describe the complete file (44 objects,
13/12/1/18 by kind, 18 objects with animations/28 entries total) now
describe this trimmed slice instead (5 objects, 2/1/1/1 by kind, 3 objects
with animations/5 entries total) -- see that describe block's own updated
wording. Layers/roomSize/scaling stay the real, complete ones (small
enough not to bother trimming).
-}


json : String
json =
    """{
    "ambientLight": "#a18993ff",
    "background": ["background"],
    "name": "Bank",
    "roomScale": 4,
    "sheet": "Bank",
    "layers": [
        {
            "name": ["near_foreground"],
            "parallax": 1.35,
            "zOrder": -2
        },
        {
            "name": ["foreground"],
            "parallax": 1.2,
            "zOrder": -1
        },
        {
            "name": ["sky"],
            "parallax": 0.25,
            "zOrder": 2
        },
        {
            "name": ["hills"],
            "parallax": 0.75,
            "zOrder": 1
        }
    ],
    "lights": [
        {
            "color1": "{1,0.985294,0.568627,0}",
            "color2": "{0,0,0,0}",
            "id": 0,
            "iradius": 41,
            "oradius": 60,
            "rate": 0,
            "clipping": [
                [
                    0,
                    0
                ],
                [
                    0,
                    0
                ]
            ],
            "position": [
                64,
                113
            ]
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
                "position": {
                    "x": -14,
                    "y": -12
                },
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
                "position": {
                    "x": -9,
                    "y": -10
                },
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
                "position": {
                    "x": 127,
                    "y": -33
                },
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
    "roomSize": {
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
            "polygon": "(266,75);(363,75)"
        },
        {
            "polygon": "(274,86);(373,86)"
        },
        {
            "polygon": "(169,58);(381,58)"
        }
    ]
}
"""
