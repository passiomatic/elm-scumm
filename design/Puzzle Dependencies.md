# Puzzle Dependencies

Every puzzle in DeloresDev, what each one needs, and which ones our port already plays. Built from `~/Projects/DeloresDev/Scripts` (rooms, yacks, `Inventory.dinky`, `Rooms/Note.dinky`, `Boot.dinky`). Updated 2026-11-06.

## How the game is won

Delores photographs subjects for the stories on her assignment. There are 30 stories (`Note.story_master_list`, `Note.dinky:16-52`), in six groups of five, ordered by difficulty.

- **A session** hands out 5 of the stories not yet completed (`Note.createStories`, `Note.dinky:103-159`). It shuffles lightly, so the picks come from about the first six remaining.
- **A photo counts** when its subject's `for_story` names an active story (`Inventory.dinky:139-140`, `Note.takePhoto`). A subject's `bad_story` gives a hint line instead.
- **Turning in:** once 5 active stories are photographed (`Note.isDone`, which counts stories, not the photos held), Natalie's "I think I'm done with the assignment" calls `Note.saveGame`. That stores the completed stories in a private pref (`Natalie.yack:140-149`, `Note.dinky:229-240`). The game then says "The prototype is now over" and the player starts a new session.
- **The ending** comes on the turn-in that leaves no story uncompleted (`Note.totalLeftToTurnin() == 0`, `Natalie.yack:147`). That takes six sessions.

So most of the game's puzzles exist to make a story's subject photographable. The Bathroom's power also persists between sessions (the `bathroom_power` pref, `Note.dinky:132`).

## The chart

How to read it:
- **Edges:** every solid edge into a step is required. Dashed edges are alternatives: any one of them is enough.
- **Shapes:** a hexagon is a story, an oval is an item or state, and *italics* name the scene.
- **Status:**
  - green: ported and playable;
  - amber: present, but reached through a stand-in, or not complete yet (a story that can be photographed but not turned in);
  - grey: not ported.

```mermaid
flowchart TB
    classDef done fill:#c8e6c9,stroke:#2e7d32,color:#1b3d1d
    classDef partial fill:#ffe9a8,stroke:#b8860b,color:#4a3800
    classDef todo fill:#eceff1,stroke:#90a4ae,color:#37474f
    classDef goal fill:#e1d5f5,stroke:#6a4c9c,color:#2e1f4a

    %% ---------- Start ----------
    OPEN["Opening: titles, Delores walks into the Nickel, gets the assignment<br/><i>TitleCards, AStreet, Nickel, Natalie yack</i><br/>missing: the camera zoom"]:::partial
    CAMERA["Open the file cabinet, take the camera;<br/>the Nickel's door won't open without it<br/><i>Nickel</i>"]:::done
    SHOOT["Take a photo: 10 shots, +3 from Natalie<br/>ported: the photo item, stories, hints, Natalie's film, flash, photo spots<br/>missing: the assignment's bounce"]:::partial
    OPEN --> CAMERA --> SHOOT

    %% ---------- Glass and water ----------
    GLASS["Order water from Sandy; Delores drinks it<br/>and keeps the empty glass<br/><i>Diner, Sandy yack</i>"]:::done
    FILLH["Fill the glass at the leaking hydrant<br/><i>MainStreet</i>"]:::done
    FILLS["Fill the glass at the repaired sink<br/><i>Bathroom</i>"]:::done
    FULL(["full glass"]):::done
    GLASS --> FILLH
    GLASS --> FILLS
    FILLH -.-> FULL
    FILLS -.-> FULL

    DISSOLVE["Pour it on the ThimbleCon poster:<br/>the glue dissolves<br/><i>Alleyway</i>"]:::done
    PULL["Pull the poster down<br/><i>Alleyway</i>"]:::done
    SCRAPE["Scrape the poster off with the screwdriver<br/><i>Alleyway</i>"]:::done
    POSTER(["ThimbleCon poster;<br/>the Ransome poster is uncovered"]):::done
    FULL --> DISSOLVE --> PULL
    PULL -.-> POSTER
    SCRAPE -.-> POSTER

    POISON["Pour it on the snapping plant:<br/>it keeps snapping<br/><i>QuickiePal</i>"]:::done
    FULL --> POISON

    %% ---------- Bathroom power ----------
    SWITCH["Flip the dead light switch<br/><i>Bathroom</i>"]:::done
    LETTER["Tell Leonard the switch doesn't work:<br/>he gives you the electricity bill<br/><i>QuickiePal, Leonard yack</i>"]:::done
    STAMPS["Ask Natalie for office supplies: stamps<br/><i>Nickel, Natalie yack</i>"]:::done
    STAMP["Put the stamps on the letter"]:::done
    MAIL["Mail the letter<br/><i>PostOffice mail drop or QuickiePal mailbox</i>"]:::done
    LIGHTS["Flip the switch: lights on<br/><i>Bathroom</i><br/>the saved game keeps the power on"]:::done
    SWITCH --> LETTER --> STAMPS --> STAMP
    LETTER --> STAMP --> MAIL --> LIGHTS

    SCREW["Pick up the screwdriver<br/><i>Bathroom</i>"]:::done
    REPAIR["Repair the faucet with the screwdriver<br/><i>Bathroom</i>"]:::done
    FLIP["Flip the toilet paper<br/><i>Bathroom</i>"]:::done
    LIGHTS --> SCREW --> REPAIR --> FILLS
    LIGHTS --> FLIP
    SCREW --> SCRAPE

    CRANK["Loosen the gas valve with the screwdriver:<br/>the Diner's fireballs go wild<br/><i>Alleyway, then Diner</i>"]:::done
    VANDAL["Vandalize the mailbox with the screwdriver<br/><i>PostOffice</i>"]:::done
    SCREW --> CRANK
    SCREW --> VANDAL

    %% ---------- Bottle ----------
    BOTTLE["Pick up the bottle<br/><i>AStreet</i>"]:::done
    NICKEL["Give the bottle to Leonard: a nickel<br/><i>QuickiePal</i>"]:::done
    BOTTLE --> NICKEL

    %% ---------- Lenore and the Bank ----------
    SIGN["Photograph the bank's Help Wanted sign<br/>Natalie never throws this photo away<br/><i>MainStreet</i>"]:::done
    HIRE["Show the photo to Lenore: she takes the job,<br/>the Bank opens, her family leaves AStreet<br/><i>AStreet</i>"]:::done
    BANK["Enter the Bank: Lenore works as the teller<br/><i>Bank</i>"]:::done
    SHOOT --> SIGN --> HIRE --> BANK

    DEVICE["Take Philipp's Dangerous Dövice<br/><i>Bank</i>"]:::done
    SHOCK["Get a shock while holding it: pour a full glass<br/>on a radio, or jab a radio or the Bathroom's<br/>switch with the screwdriver<br/><i>Diner, SheriffsOffice, Bathroom</i>"]:::done
    ACTIVATE["Activate the powered device:<br/>the mansion blows up<br/><i>Vista</i>"]:::done
    BANK --> DEVICE --> SHOCK --> ACTIVATE
    FULL -.-> SHOCK
    SCREW -.-> SHOCK

    %% ---------- Chuckie ----------
    CANDY["Look at the candy display, take a Ransome candy<br/><i>QuickiePal</i>"]:::done
    CHUCKIE["Give the candy to Chuckie<br/><i>AStreet, or the Bank later</i>"]:::done
    CANDY --> CHUCKIE

    %% ---------- BookStore ----------
    LADDER["Climb and push the library ladders<br/><i>BookStore</i>"]:::done
    BOOK["Take the Fortran book from the top shelf<br/><i>BookStore</i>"]:::done
    LADDER --> BOOK

    %% ---------- Seeing double ----------
    KEY["Distract the Sheriff (open drawers, radio on),<br/>take the jail key; it only appears<br/>while seeing_double is an active story<br/><i>SheriffsOffice</i>"]:::done
    UNLOCK["Unlock the jail door"]:::done
    ASK["Talk to the Sheriff until he asks you<br/>to fetch the Coroner"]:::done
    LURE["Radio on: the Sheriff goes into the jail<br/>to turn it off; close the door on him"]:::done
    FETCH["Tell the Coroner the Sheriff wants him<br/><i>CoronersOffice</i>"]:::done
    DOUBLE["Back in the office: Sheriff and Coroner<br/>argue through the bars"]:::done
    KEY --> UNLOCK --> LURE
    ASK -- "before he's locked in" --> LURE
    LURE --> FETCH --> DOUBLE

    %% ---------- Dust ----------
    DUST["Pick up 10 specks of dust<br/>one per scene, respawning every 5 minutes<br/><i>any scene</i>"]:::done

    %% ---------- Stories ----------
    subgraph STORIES["The 30 stories: photograph 5 active ones per session"]
        direction TB
        FREE{{"13 stories that only need the subject reached:<br/>editor, patriotic, trash, thimbleweed_county, bones,<br/>road_safety, videogames, hotel, pillow_bears, poetry,<br/>history_of_phone, tiny_clock, gambling<br/>photographable now: patriotic, trash, poetry, thimbleweed_county,<br/>videogames, road_safety, pillow_bears, tiny_clock, gambling, hotel, bones,<br/>history_of_phone"}}:::partial
        S_BADWATER{{"bad_water"}}:::partial
        S_THIMBLECON{{"thimblecon"}}:::partial
        S_RANSOME{{"ransome"}}:::partial
        S_WILDLIFE{{"wildlife"}}:::partial
        S_JEFFERSON{{"jefferson"}}:::partial
        S_SELFIE{{"selfie"}}:::partial
        S_DISGUSTING{{"disgusting"}}:::partial
        S_CATS{{"cats"}}:::partial
        S_DANGER{{"danger_job"}}:::partial
        S_VANDAL{{"vandalism"}}:::partial
        S_TELLER{{"bankteller"}}:::partial
        S_MANSION{{"mansion"}}:::partial
        S_POVERTY{{"poverty"}}:::partial
        S_DEADLANG{{"dead_languages"}}:::partial
        S_BIRDEYE{{"birdeye_view"}}:::partial
        S_DOUBLE{{"seeing_double"}}:::partial
        S_CLEANING{{"cleaning_up"}}:::partial
    end

    FULL --> S_BADWATER
    POSTER --> S_THIMBLECON
    POSTER --> S_RANSOME
    POISON --> S_WILDLIFE
    NICKEL --> S_JEFFERSON
    LIGHTS --> S_SELFIE
    LIGHTS --> S_DISGUSTING
    FLIP --> S_CATS
    CRANK --> S_DANGER
    VANDAL --> S_VANDAL
    BANK --> S_TELLER
    ACTIVATE --> S_MANSION
    CHUCKIE --> S_POVERTY
    BOOK --> S_DEADLANG
    LADDER --> S_BIRDEYE
    DOUBLE --> S_DOUBLE
    DUST --> S_CLEANING
    SHOOT --> STORIES

    TURNIN["Turn in the assignment to Natalie<br/>saves the completed stories<br/><i>Nickel, Natalie yack</i>"]:::todo
    ENDING(("Ending<br/>all 30 stories,<br/>six sessions")):::goal
    STORIES --> TURNIN --> ENDING
```

### Where each step comes from

| Step | Source |
|---|---|
| Camera, and the Nickel's door | `Nickel.dinky:233-238, 309-318` |
| Water from Sandy (only while the gas valve is normal) | `Sandy.yack:19-22, 96-137` |
| Hydrant fill (it leaks from the start: `isWaterSource = YES`) | `MainStreet.dinky:115, 181-197` |
| Sink fill, after the repair | `Bathroom.dinky:214-227, 302-334` |
| Dissolve, pull, scrape | `Alleyway.dinky:154-188` |
| Ransome poster: its hotspot sits under the ThimbleCon poster's, only the "poster edge" shows | `Alleyway.json` hotspots, `Alleyway.dinky:43-62` |
| Snapping plant: it stops snapping when you step away, unless poisoned | `QuickiePal.dinky:114-155` |
| Light switch, Leonard's letter | `Bathroom.dinky:113-130`, `Leonard.yack:28, 41-50` |
| Stamps (needs the letter in the inventory) | `Natalie.yack:117-129`, `Inventory.dinky:345-351` |
| Mailing (any object with `accepts_mail`) | `Inventory.dinky:320-332`, `PostOffice.dinky:84`, `QuickiePal.dinky:158-166` |
| Screwdriver, toilet paper, mirror (all need the lights) | `Bathroom.dinky:338-438` |
| Gas valve; leaving MainStreet through `gasOffTrigger` resets it | `Alleyway.dinky:225-256`, `Diner.dinky:82-103`, `MainStreet.dinky:492-496` |
| Mailbox | `PostOffice.dinky:136-176` |
| Bottle, nickel | `AStreet.dinky:268-283`, `Inventory.dinky:368-385` |
| Bank sign photo, Lenore | `MainStreet.dinky:277-298`, `Lenore.yack:107-137`, `DefineActors.dinky:302-305` |
| Bank entry, Lenore as teller | `Bank.dinky:21-44`, `DefineActors.dinky:288-289` |
| Device: the shock powers it whoever causes it; pouring the glass on a radio calls the screwdriver's `jab_with` without checking you have one | `Bank.dinky:133-151`, `Inventory.dinky:454-474`, `Diner.dinky:281-291`, `SheriffsOffice.dinky:520-530` |
| Mansion | `Inventory.dinky:511-552`, `Vista.dinky:121-136` |
| Candy, Chuckie | `QuickiePal.dinky:215-246`, `DefineActors.dinky:362-385` |
| Ladders, Fortran book, top window: the book and the window sit at the height of the upper ladder (`BookStore.wimpy` positions) | `BookStore.dinky:14-58, 346-394` |
| Seeing double | `SheriffsOffice.dinky:54-320, 486-498, 609-652`, `Sheriff.yack:71-85`, `Coroner.yack:63-81` |
| Dust | `DustHelpers.dinky:31-75`, `Inventory.dinky:651-686`, `Settings.dinky:58` |

## The 13 photo-only stories

These need the subject's scene and the story to be active, nothing else.

| Story | Subjects | Scenes ported? |
|---|---|---|
| editor | Natalie | Nickel: yes |
| patriotic | the calendar | PostOffice: yes |
| trash | notes 2 and 5, the trash can, the bottle, the dumpster; the Alleyway trash can; the Bathroom's and the Bank's trash cans | AStreet, Alleyway: yes |
| thimbleweed_county | the Thimbleweed sign (also videogames); the Nickel's map and historic photos; City Hall's seal | MainStreet, CityHall: yes |
| bones | the skeleton | CoronersOffice: yes |
| road_safety | three traffic cones; another at Vista | MainStreet, Vista: yes |
| videogames | the Thimbleweed sign; the BookStore's mummy | MainStreet: yes |
| hotel | the hotel | Vista: yes |
| pillow_bears | the electronics store's door and sign | MainStreet: yes |
| poetry | note 7; the BookStore's poem (on the lower ladder's level) | AStreet: yes |
| history_of_phone | the phones in the Sheriff's office and the Bank | SheriffsOffice: yes |
| tiny_clock | Willie's watch repair sign | MainStreet: yes |
| gambling | the lotto | QuickiePal: yes |

## Where the port stands

**Ported steps (green):**
- picking up the bottle, and giving it to Leonard for its nickel deposit;
- the Bathroom's power: Leonard's electricity bill, Natalie's stamps, stamping it and mailing it at either mail drop. It stays on, as DeloresDev's `bathroom_power` pref keeps it into later sessions: there are no sessions here, and the saved game keeps `Bathroom.has_power` (`design/Save Games.md`);
- Natalie's film and photo review, from her yack or by giving her a photo;
- filling the glass at the hydrant;
- dissolving the glue;
- pulling the ThimbleCon poster down, or scraping it off with the screwdriver;
- loosening the Alleyway's gas valve with the screwdriver: the Diner's fireballs go wild, and Dave and the fireballs make the danger_job photo, until Delores walks out of MainStreet's `gasOffTrigger` (or tightens the valve);
- photographing the bank's job posting (a kept photo, marked for Lenore);
- hiring Lenore, by showing her the photo or through her yack: the Bank opens, and she works the counter with Peter and Chuckie moved in;
- vandalizing the Post Office mailbox;
- poisoning the snapping plant;
- taking a Ransome candy dispenser, and giving it to Chuckie, after which he lets Delores photograph him;
- in the Bathroom: flipping the dead light switch, picking up the screwdriver, repairing the faucet, filling the glass at the sink, flipping the toilet paper;
- the shock: jabbing the Diner's or the SheriffsOffice's radio, or the Bathroom's switch, with the screwdriver, or pouring the full glass on a radio; it powers the strange device when Delores carries it;
- taking the strange device from the Bank and, powered, activating it at Vista: the mansion blows up, for the mansion story (anywhere else, or without power, it only clicks);
- in the BookStore: pushing the library ladders along their rails and climbing them, reading the poem, taking the Fortran book from the top shelf;
- reading the assignment, the Fortran book and the Nickel's headlines: their close-ups, left with ESC or the back button;
- picking up specks of dust, one in every scene but the Bathroom, and photographing 10 of them for cleaning_up (`delores/Dust.zak`);
- in the SheriffsOffice: taking the jail key while the Sheriff closes a drawer, unlocking the jail door, and locking him in once the radio lures him there; asking him to fetch the Coroner, telling the Coroner, and photographing the two arguing through the bars (the Coroner finds no Sheriff if he isn't locked in).

**Stand-ins (amber):**
- the opening starts the game (DeloresDev's StartScreen before it won't be ported), without its camera zoom into AStreet, and it can always be skipped, since nothing records that it was seen;
- taking a photo doesn't bounce the assignment's icon (`bounceInventory`);
- All 30 stories can be photographed in the ported scenes (editor, patriotic, trash, poetry, thimbleweed_county, videogames, road_safety, pillow_bears, tiny_clock, gambling, hotel, bones, history_of_phone, bankteller, thimblecon, ransome, bad_water, vandalism, wildlife, selfie, disgusting, cats, seeing_double, dead_languages, birdeye_view, danger_job, cleaning_up, jefferson, poverty, mansion), but not turned in yet.

**Scenes with scripts:** Diner, MainStreet, Alleyway, AStreet, PostOffice, QuickiePalOutside, QuickiePal, Vista, CityHall, CoronersOffice, Bathroom, Nickel, SheriffsOffice, Bank, BookStore, TitleCards. Close-ups: Assignment (DeloresDev's Note), Book and Newspaper ported, the Ending not started (see `design/Unimplemented.md`). Won't do: StartScreen.

**What blocks the most:**
- **Turning in:** Natalie's turn-in, which needs her yack, and somewhere to keep completed stories between sessions. Every hexagon stays amber until then.
- **Yacks:** Natalie's turn-in is the only dialogue step left. Sandy's glass, Leonard's letter, Natalie's stamps and film, Lenore's job and the Sheriff/Coroner errand are ported.

## Not in the chart

- **Clues.** `heardAbout` subjects (franklin, hydrant, willie1, willie2, bullet_hole, phone, circus, ai, boris) flash the screen and count towards `heard_about_count`. Only dialogue reads them:
  - circus: the Sheriff and Morena;
  - boris: the Coroner;
  - two or more clues: Morena's "anything odd?".

  None gates a story or the ending. Ported: the flash (`heard_about`, `Globals.zak`) for all but willie2 and bullet_hole, whose MainStreet flashbacks aren't ported; and the yacks' reads, the Sheriff's, the Coroner's and Morena's.
- **Optional detours:**
  - Morena's hint about the Fortran book;
  - tightening or loosening the hydrant with the screwdriver (tight, it gives no water);
  - reading the bank sign before talking to Lenore (a second dialogue route to the job, `Lenore.yack:39-41, 86-91`).
- **Dead ends by design:**
  - the Alleyway's diner back door;
  - MainStreet's BStreet and highway exits;
  - the Post Office boxes;
  - City Hall's fountain;
  - the dime (commented out in `AStreet.dinky:240-255`).
