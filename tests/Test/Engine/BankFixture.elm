module Test.Engine.BankFixture exposing (json)


{-| The real, complete src/Game/Bank.json content, embedded verbatim (via a
script that read the file directly, not hand-copied) so Test.Engine.Scene
can prove Engine.Scene.codec actually decodes the real demo file, lights and
all -- the codec only reads the fields it knows about, so their presence
must not break decoding, exactly like a real fetched file will have them.
-}


json : String
json =
    """{
    "ambientLight": "{0.631373,0.537255,0.576471,1}",
    "background": "background",
    "name": "Bank",
    "roomScale": 4,
    "sheet": "Bank",
    "layers": [
        {
            "name": "near_foreground",
            "parallax": 1.35,
            "zOrder": -2
        },
        {
            "name": "foreground",
            "parallax": 1.2,
            "zOrder": -1
        },
        {
            "name": "sky",
            "parallax": 0.25,
            "zOrder": 2
        },
        {
            "name": "hills",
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
        },
        {
            "color1": "{1,0.985294,0.568627,0}",
            "color2": "{0,0,0,0}",
            "id": 1,
            "iradius": 50,
            "oradius": 73,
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
                305,
                133
            ]
        },
        {
            "color1": "{1,0.985294,0.568627,0}",
            "color2": "{0,0,0,0}",
            "id": 2,
            "iradius": 46,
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
                449,
                127
            ]
        },
        {
            "color1": "{1,0.985294,0.568627,0}",
            "color2": "{0,0,0,0}",
            "id": 3,
            "iradius": 53,
            "oradius": 79,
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
                574,
                127
            ]
        },
        {
            "color1": "{1,0.95963,0.656863,0}",
            "color2": "{1,0.668972,0.196078,0}",
            "id": 4,
            "iradius": 35,
            "oradius": 88,
            "rate": 0.0105,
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
                417,
                92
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
                "min": {
                    "x": -14,
                    "y": -12
                },
                "max": {
                    "x": 13,
                    "y": 13
                }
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
                "min": {
                    "x": -9,
                    "y": -10
                },
                "max": {
                    "x": 8,
                    "y": 11
                }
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
            "name": "bankPainting",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Back",
            "zOrder": 49,
            "hotspot": {
                "min": {
                    "x": -7,
                    "y": -24
                },
                "max": {
                    "x": 71,
                    "y": 14
                }
            },
            "position": {
                "x": 483,
                "y": 154
            },
            "usePosition": {
                "x": 40,
                "y": -85
            },
            "usepos2": [
                40,
                -103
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
            "name": "frontDoor",
            "kind": "Default",
            "useDirection": "Left",
            "usedir2": "Left",
            "zOrder": 168,
            "animations": [
                {
                    "name": "closed",
                    "frames": [
                        "door_opening2",
                        "door_opening1",
                        "door_closed"
                    ]
                },
                {
                    "name": "open",
                    "frames": [
                        "door_opening1",
                        "door_opening2",
                        "door_open"
                    ]
                }
            ],
            "hotspot": {
                "min": {
                    "x": -21,
                    "y": -57
                },
                "max": {
                    "x": 20,
                    "y": 60
                }
            },
            "position": {
                "x": 16,
                "y": 108
            },
            "usePosition": {
                "x": 5,
                "y": -53
            },
            "usepos2": [
                55,
                -55
            ]
        },
        {
            "name": "bankSign",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Back",
            "zOrder": 88,
            "hotspot": {
                "min": {
                    "x": -25,
                    "y": -26
                },
                "max": {
                    "x": 37,
                    "y": 24
                }
            },
            "position": {
                "x": 132,
                "y": 149
            },
            "usePosition": {
                "x": 5,
                "y": -83
            },
            "usepos2": [
                5,
                -95
            ]
        },
        {
            "name": "bankKeySlot",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 99,
            "hotspot": {
                "min": {
                    "x": -8,
                    "y": -8
                },
                "max": {
                    "x": 8,
                    "y": 8
                }
            },
            "position": {
                "x": 360,
                "y": 138
            },
            "usePosition": {
                "x": 0,
                "y": -58
            }
        },
        {
            "name": "clockGears",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 136,
            "hotspot": {
                "min": {
                    "x": -7,
                    "y": 59
                },
                "max": {
                    "x": 7,
                    "y": 74
                }
            },
            "position": {
                "x": 218,
                "y": 84
            },
            "usePosition": {
                "x": 1,
                "y": -15
            }
        },
        {
            "name": "bankTeller",
            "kind": "Prop",
            "zOrder": 77,
            "animations": [
                {
                    "name": "default",
                    "frames": [
                        "teller"
                    ]
                }
            ],
            "position": {
                "x": 317,
                "y": 116
            }
        },
        {
            "name": "bankBankVaultDoor",
            "kind": "Prop",
            "zOrder": 95,
            "position": {
                "x": 359,
                "y": 151
            }
        },
        {
            "name": "triggerTest",
            "kind": "Trigger",
            "useDirection": "Front",
            "zOrder": 90,
            "hotspot": {
                "min": {
                    "x": 127,
                    "y": -33
                },
                "max": {
                    "x": 234,
                    "y": -15
                }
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
        },
        {
            "name": "bankManagerSpot",
            "kind": "Spot",
            "useDirection": "Left",
            "position": {
                "x": 541,
                "y": 63
            }
        },
        {
            "name": "bankKey",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 82,
            "animations": [
                {
                    "name": "state0",
                    "frames": [
                        "key"
                    ]
                }
            ],
            "hotspot": {
                "min": {
                    "x": -4,
                    "y": -5
                },
                "max": {
                    "x": 4,
                    "y": 7
                }
            },
            "position": {
                "x": 486,
                "y": 112
            },
            "usePosition": {
                "x": -12,
                "y": -45
            }
        },
        {
            "name": "bankDesk",
            "kind": "Prop",
            "zOrder": 66,
            "animations": [
                {
                    "name": "default",
                    "frames": [
                        "desk"
                    ]
                }
            ],
            "position": {
                "x": 522,
                "y": 72
            }
        },
        {
            "name": "phone",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 66,
            "animations": [
                {
                    "name": "default",
                    "frames": [
                        "phone_receiver_on"
                    ]
                },
                {
                    "name": "state1",
                    "frames": [
                        "phone_receiver_off"
                    ]
                }
            ],
            "hotspot": {
                "min": {
                    "x": -7,
                    "y": -7
                },
                "max": {
                    "x": 14,
                    "y": 8
                }
            },
            "position": {
                "x": 495,
                "y": 94
            },
            "usePosition": {
                "x": 4,
                "y": -44
            }
        },
        {
            "name": "guestChair",
            "kind": "Prop",
            "zOrder": 59,
            "animations": [
                {
                    "name": "here",
                    "frames": [
                        "guest_chair"
                    ]
                },
                {
                    "name": "gone",
                    "frames": []
                }
            ],
            "position": {
                "x": 455,
                "y": 81
            }
        },
        {
            "name": "bankManagerChair",
            "kind": "Prop",
            "zOrder": 66,
            "animations": [
                {
                    "name": "default",
                    "frames": [
                        "desk_chair"
                    ]
                }
            ],
            "position": {
                "x": 565,
                "y": 79
            }
        },
        {
            "name": "bankKeyHolder",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 85,
            "hotspot": {
                "min": {
                    "x": -28,
                    "y": 31
                },
                "max": {
                    "x": -6,
                    "y": 38
                }
            },
            "position": {
                "x": 504,
                "y": 85
            },
            "usePosition": {
                "x": -28,
                "y": -17
            }
        },
        {
            "name": "banktellerPanSpot",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 418,
                "y": 59
            }
        },
        {
            "name": "bankTellerTalkSpot",
            "kind": "Spot",
            "useDirection": "Back",
            "position": {
                "x": 296,
                "y": 73
            }
        },
        {
            "name": "bankTellerSpot2",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 366,
                "y": 82
            }
        },
        {
            "name": "bankTelephoneManagerUseSpot",
            "kind": "Spot",
            "useDirection": "Right",
            "position": {
                "x": 553,
                "y": 54
            }
        },
        {
            "name": "bankmanagerGiveSpot",
            "kind": "Spot",
            "useDirection": "Right",
            "position": {
                "x": 480,
                "y": 60
            }
        },
        {
            "name": "bankDeskClipping",
            "kind": "Prop",
            "zOrder": 44,
            "position": {
                "x": 530,
                "y": 73
            }
        },
        {
            "name": "bankAnimalFigurine",
            "kind": "Default",
            "useDirection": "Right",
            "zOrder": 53,
            "animations": [
                {
                    "name": "state0",
                    "frames": [
                        "animal_figurine"
                    ]
                }
            ],
            "hotspot": {
                "min": {
                    "x": -6,
                    "y": -5
                },
                "max": {
                    "x": 6,
                    "y": 4
                }
            },
            "position": {
                "x": 507,
                "y": 90
            },
            "usePosition": {
                "x": -23,
                "y": -33
            }
        },
        {
            "name": "jumpSpot",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 327,
                "y": 52
            }
        },
        {
            "name": "strangeDevice",
            "kind": "Default",
            "useDirection": "Back",
            "zOrder": 59,
            "animations": [
                {
                    "name": "here",
                    "frames": [
                        "strange_device"
                    ]
                },
                {
                    "name": "gone",
                    "frames": []
                }
            ],
            "hotspot": {
                "min": {
                    "x": -9,
                    "y": -7
                },
                "max": {
                    "x": 10,
                    "y": 7
                }
            },
            "position": {
                "x": 515,
                "y": 87
            },
            "usePosition": {
                "x": 1,
                "y": -37
            }
        },
        {
            "name": "leatherChair",
            "kind": "Prop",
            "zOrder": 64,
            "animations": [
                {
                    "name": "here",
                    "frames": [
                        "chair"
                    ]
                },
                {
                    "name": "gone",
                    "frames": []
                }
            ],
            "position": {
                "x": 455,
                "y": 86
            }
        },
        {
            "name": "PeterSpot",
            "kind": "Spot",
            "useDirection": "Left",
            "position": {
                "x": 454,
                "y": 61
            }
        },
        {
            "name": "ChuckieSpot",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 394,
                "y": 72
            }
        },
        {
            "name": "PeterTalkSpot",
            "kind": "Spot",
            "useDirection": "Right",
            "position": {
                "x": 401,
                "y": 60
            }
        },
        {
            "name": "ChuckieTalkSpot",
            "kind": "Spot",
            "useDirection": "Back",
            "position": {
                "x": 386,
                "y": 59
            }
        },
        {
            "name": "bankTellerPhotoSpot",
            "kind": "Spot",
            "useDirection": "Back",
            "position": {
                "x": 303,
                "y": 55
            }
        },
        {
            "name": "trashcan",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Back",
            "zOrder": 91,
            "animations": [
                {
                    "name": "gone",
                    "frames": []
                },
                {
                    "name": "here",
                    "frames": [
                        "trash_can_off"
                    ]
                },
                {
                    "name": "fire",
                    "frames": [
                        "trash_can_on"
                    ]
                }
            ],
            "hotspot": {
                "min": {
                    "x": -10,
                    "y": -34
                },
                "max": {
                    "x": 12,
                    "y": -2
                }
            },
            "position": {
                "x": 414,
                "y": 115
            },
            "usePosition": {
                "x": 1,
                "y": -38
            },
            "usepos2": [
                -5,
                -54
            ]
        },
        {
            "name": "trashcanFire",
            "kind": "Prop",
            "zOrder": 91,
            "animations": [
                {
                    "name": "gone",
                    "frames": []
                },
                {
                    "loop": 1,
                    "name": "fire",
                    "frames": [
                        "fire_1",
                        "fire_2",
                        "fire_3",
                        "fire_4"
                    ]
                }
            ],
            "position": {
                "x": 413,
                "y": 126
            }
        },
        {
            "layer": 2,
            "name": "star1",
            "kind": "Prop",
            "zOrder": 108,
            "animations": [
                {
                    "layer": 2,
                    "name": "default",
                    "frames": [
                        "astar_blue"
                    ]
                }
            ],
            "position": {
                "x": 9,
                "y": 142
            }
        },
        {
            "layer": 2,
            "name": "star2",
            "kind": "Prop",
            "zOrder": 119,
            "animations": [
                {
                    "layer": 2,
                    "name": "default",
                    "frames": [
                        "astar_white"
                    ]
                }
            ],
            "position": {
                "x": 395,
                "y": 144
            }
        },
        {
            "layer": 2,
            "name": "starB1",
            "kind": "Prop",
            "zOrder": 119,
            "animations": [
                {
                    "layer": 2,
                    "name": "default",
                    "frames": [
                        "astar_cross1"
                    ]
                }
            ],
            "position": {
                "x": 383,
                "y": 152
            }
        },
        {
            "name": "light1",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 64,
                "y": 113
            }
        },
        {
            "name": "light2",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 305,
                "y": 133
            }
        },
        {
            "name": "light3",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 449,
                "y": 127
            }
        },
        {
            "name": "light4",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 574,
                "y": 127
            }
        },
        {
            "name": "firelight",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 417,
                "y": 92
            }
        }
    ],
    "roomBounds": {
        "min": {
            "x": 0,
            "y": 0
        },
        "max": {
            "x": 624,
            "y": 180
        }
    },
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
            "polygon": "(266,75);(363,75);(387,70);(402,70);(411,71);(413,78);(420,78);(427,73);(444,70);(528,70);(528,67);(469,67);(444,66);(422,63);(383,64);(173,64);(169,58);(163,50);(0,50);(32,58);(42,59);(72,66);(169,66);(176,71);(266,71)"
        },
        {
            "polygon": "(274,86);(373,86);(369,81);(271,81)"
        },
        {
            "polygon": "(169,58);(381,58);(383,64);(422,63);(455,53);(482,58);(503,52);(594,55);(604,30);(331,32);(163,50)"
        }
    ]
}
"""
