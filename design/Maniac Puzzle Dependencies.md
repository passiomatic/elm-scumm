# Maniac Puzzle Dependencies

Every puzzle in Maniac Mansion Deluxe, what each one needs, and which ones our port already plays. Updated 2026-10-28.

Built from three walkthroughs of the original PC game:
- Christophe Desmecht's FAQ, one full route per kid ([GameRevolution](https://www.gamerevolution.com/?p=29595));
- Exodist's FAQ ([Cyberly](https://www.cyberly.org/game-cheats/pc-walkthroughs/maniac-mansion-faq.html), from GameFAQs);
- CaliMonk's solution ([Adventure Gamers](https://adventuregamers.com/walkthroughs/maniac-mansion)).

Where they were vague, disagreed, or where Deluxe might differ from the original, the step was checked against Deluxe's own decrypted room scripts (`../Manic Mansion Deluxe Assets/export/Scripts/RoomN.ags.txt`) or its disassembled global script (`tools/decode_global_script.py --dump`). The **Source** table says which steps were checked this way. The rest are from the walkthroughs only.

## How the game is won

Dave and two kids the player picks break into the mansion to rescue Sandy. She is held in the meteor's room behind Dr. Fred's lab, at the far end of the dungeon.

- **The party:** Dave is always in it. The other two come from Bernard, Michael, Wendy, Syd, Razor and Jeff. Many steps only one kid can do (see "Who can do what"), so the party decides which routes exist.
- **Getting in:** the lab needs the old rusty key (dungeon door), the glowing key (the outer door's two padlocks) and Dr. Fred's Meteor Mess high score, which is the inner door's code. Past that, the Purple Tentacle guards the lab, and the kid needs some way past him.
- **The finish:** wear the radiation suit (the meteor room shoots fireballs), open the meteor room with Weird Ed's card key, and pull the switch.
- **The ending** depends on what happens to the meteor:
  - the Meteor Police arrest it;
  - it gets a book contract and becomes a famous writer;
  - it is put in the Edsel's trunk and launched into space.

  Which kid does the finish also changes the ending; Dave can be killed off so another kid does it.

Nearly the whole game is collecting the three ways in and one way past the Purple Tentacle. There is no score and no session structure, unlike Delores.

## Who can do what

| Kid | Only they can | Watch out | Deluxe source |
|---|---|---|---|
| Dave | nothing | always in the party | |
| Bernard | fix the phone; take the radio tube and fit it in the radio, which calls the Meteor Police | flees from the Green Tentacle | `Room5:280`, `Room4:252`, `Room15:244`, `Room12:87` |
| Jeff | fix the phone | nothing else | `Room5:280` |
| Michael | develop film in the darkroom, which wins over Weird Ed | | `Room13:241` |
| Wendy | rewrite Dr. Fred's manuscript at the typewriter | | `Room22:394` |
| Syd, Razor | play the piano onto a tape, which gets the Green Tentacle's demo tape | can microwave the hamster, a death trap | `Room8:147`, `Room25:275` |

Jeff's phone fix is a Deluxe detail: Desmecht's FAQ says he couldn't find a use for Jeff.

## The chart

How to read it:
- **Edges:** every solid edge into a step is required. Dashed edges are alternatives: any one of them is enough.
- **Shapes:** a hexagon is a way past the Purple Tentacle or an ending, an oval is an item or state, and *italics* name the scene.
- **Status:**
  - green: ported and playable;
  - amber: present, but reached through a stand-in, or not complete yet;
  - grey: not ported.

  See "Where the port stands" for what each colored step covers.

```mermaid
flowchart TB
    classDef done fill:#c8e6c9,stroke:#2e7d32,color:#1b3d1d
    classDef partial fill:#ffe9a8,stroke:#b8860b,color:#4a3800
    classDef todo fill:#eceff1,stroke:#90a4ae,color:#37474f
    classDef goal fill:#e1d5f5,stroke:#6a4c9c,color:#2e1f4a

    %% ---------- Start ----------
    PARTY["Pick two kids to go with Dave<br/><i>Room50</i>"]:::todo
    FRONT["Pull the doormat, take the key,<br/>unlock the front door<br/><i>Room2 front yard</i>"]:::done
    PARTY --> FRONT

    GARGOYLE["Pull the right gargoyle: the basement door opens,<br/>a second kid walks through<br/><i>Room3 main hall</i>"]:::partial
    SILVER["Turn on the light, take the silver key<br/><i>Room31 basement</i>"]:::todo
    FRONT --> GARGOYLE --> SILVER

    %% ---------- Ground floor pickups ----------
    KITCHEN["Dodge Nurse Edna, take the flashlight;<br/>open the fridge, take the Pepsi<br/><i>Room25 kitchen</i>"]:::done
    PANTRY["Take the fruit drinks and the glass jar<br/><i>Room27 pantry</i>"]:::done
    STUDIO["Take the wax fruit and the paint remover<br/><i>Room7 studio</i>"]:::done
    FRONT --> KITCHEN
    FRONT --> PANTRY
    FRONT --> STUDIO

    %% ---------- Green Tentacle on the stairs ----------
    GT["Give the Green Tentacle the wax fruit,<br/>then the fruit drinks: he lets you upstairs<br/>not Bernard; he won't take the Pepsi<br/><i>Room12 third floor</i>"]:::partial
    STUDIO --> GT
    PANTRY --> GT
    UPSTAIRS(["the top floor is open"]):::todo
    GT --> UPSTAIRS

    DIME1["Take the dime<br/><i>Room15 radio room</i>"]:::todo
    GTROOM["Climb the ladder, take the record<br/>and the yellow key<br/><i>Room16 Green Tentacle's room</i>"]:::todo
    HUNK["Use the Hunk-O-Matic: strong enough<br/>for the grate and the garage door<br/><i>Room20 gym</i>"]:::todo
    UPSTAIRS --> DIME1
    UPSTAIRS --> GTROOM
    UPSTAIRS --> HUNK

    %% ---------- Old rusty key ----------
    LAMP["Turn on the lamp, open the loose panel,<br/>take the blank cassette tape<br/><i>Room5 library</i>"]:::done
    VASE["Tape in the recorder, record on the Victrola,<br/>both on: the vase shatters, the tape keeps the sound<br/><i>Room8 music room</i>"]:::partial
    CHANDELIER["Play that tape in the cabinet's player:<br/>the chandelier shatters<br/><i>Room4 living room</i>"]:::done
    RUSTY(["old rusty key:<br/>opens the dungeon door"]):::todo
    FRONT --> LAMP
    LAMP --> VASE
    GTROOM --> VASE
    VASE --> CHANDELIER --> RUSTY

    %% ---------- Package ----------
    PACKAGE["When the doorbell rings, a kid waiting at the mailbox<br/>takes Weird Ed's package before he gets down<br/><i>Room2</i>"]:::todo
    STAMPS(["stamps: open the package,<br/>they fall off"]):::todo
    FRONT --> PACKAGE --> STAMPS

    %% ---------- Pool ----------
    GRATE["Pull the bushes, pull the grate open<br/><i>Room2, into Room36 under the pool</i>"]:::partial
    POOLDOOR["Unlock the pantry's back door<br/>with the silver key<br/><i>Room27 to Room28 pool</i>"]:::todo
    VALVE["Turn the water valve on: the pool drains;<br/>a kid at the bottom takes the radio<br/>and the glowing key; turn it back off<br/><i>Room36, Room29 pool bottom</i>"]:::todo
    HUNK --> GRATE
    SILVER --> POOLDOOR
    GRATE --> VALVE
    POOLDOOR --> VALVE
    GLOWING(["glowing key:<br/>opens the two padlocks"]):::todo
    BATTERIES(["batteries: open the radio,<br/>put them in the flashlight"]):::todo
    VALVE --> GLOWING
    VALVE --> BATTERIES
    KITCHEN --> BATTERIES

    POOLWATER["Fill the glass jar at the pool<br/><i>Room28</i>"]:::todo
    POOLDOOR --> POOLWATER
    PANTRY --> POOLWATER

    %% ---------- Garage ----------
    GARAGE["Open the gate and the garage door;<br/>take the faucet handle from the shelf;<br/>open the Edsel's trunk with the yellow key, take the tools<br/><i>Room30 garage</i>"]:::todo
    POOLDOOR --> GARAGE
    HUNK --> GARAGE
    GTROOM --> GARAGE

    %% ---------- Power and the wires ----------
    BLOTCH["Paint brush dipped in paint remover on the paint blotch:<br/>a door to the wires room<br/><i>Room22 plant room</i>"]:::todo
    BREAKERS["A kid opens the fuse box and turns the breakers off;<br/>the Purple Tentacle comes to check; back on before a meltdown<br/><i>Room31</i>"]:::todo
    WIRES["Fix the wires with the tools while the power is off,<br/>by flashlight: the arcade gets power<br/><i>Room24</i>"]:::todo
    UPSTAIRS --> BLOTCH
    STUDIO --> BLOTCH
    GARGOYLE --> BREAKERS
    BLOTCH --> WIRES
    BREAKERS --> WIRES
    GARAGE --> WIRES
    BATTERIES --> WIRES

    %% ---------- Weird Ed's room ----------
    DOORBELL["Ring the doorbell: Weird Ed goes down to answer it;<br/>take the hamster, the card key, and a dime<br/>from the piggy bank<br/><i>Room2, then Room19 Ed's room</i>"]:::todo
    UPSTAIRS --> DOORBELL
    GRATE -.-> DOORBELL
    CARDKEY(["card key:<br/>opens the meteor room"]):::todo
    DOORBELL --> CARDKEY

    %% ---------- Edna's safe ----------
    TED["Faucet handle on the shower, turn it on:<br/>Dead Cousin Ted's message has Edna's number<br/><i>Room21 bathroom</i>"]:::todo
    PHONE["Fix the phone with the tools<br/>Bernard or Jeff<br/><i>Room5</i>"]:::todo
    CALL["Call Edna: she stays on the phone"]:::todo
    CAUGHT["Let Edna catch another kid:<br/>her room is empty meanwhile"]:::todo
    EDNAOUT(["Edna is out of her room"]):::todo
    GARAGE --> TED
    UPSTAIRS --> TED
    GARAGE --> PHONE
    TED --> CALL
    PHONE --> CALL
    CALL -.-> EDNAOUT
    CAUGHT -.-> EDNAOUT
    ATTIC["Take the small key; climb to the attic,<br/>turn on the light, open the painting: the safe<br/><i>Room17 Edna's room, Room18 attic</i>"]:::todo
    EDNAOUT --> ATTIC

    PLANT["Pepsi, then the jar of pool water,<br/>for the man-eating plant: climb it to the hatch<br/><i>Room22</i>"]:::todo
    TELESCOPE["Two dimes in the coin slot, the right button twice,<br/>look through the telescope: the safe's combination<br/><i>Room23</i>"]:::todo
    KITCHEN --> PLANT
    POOLWATER --> PLANT
    UPSTAIRS --> PLANT
    PLANT --> TELESCOPE
    DIME1 --> TELESCOPE
    DOORBELL --> TELESCOPE
    SAFE["Open the safe with the combination,<br/>take the sealed envelope<br/><i>Room18</i>"]:::todo
    ATTIC --> SAFE
    TELESCOPE --> SAFE

    QUARTER(["quarter: open the envelope"]):::todo
    SAFE --> QUARTER

    %% ---------- Lab code ----------
    FREDPLAYS["Watch Dr. Fred play Meteor Mess<br/>a cutscene, sooner or later<br/><i>Room43</i>"]:::todo
    ARCADE["Quarter in the Meteor Mess machine:<br/>Dr. Fred's high score is the lab's code<br/><i>Room11 arcade</i>"]:::todo
    QUARTER --> ARCADE
    WIRES --> ARCADE
    FREDPLAYS --> ARCADE
    LABCODE(["the lab's code"]):::todo
    ARCADE --> LABCODE

    %% ---------- Mailing for a contract ----------
    STEAM["Sealed envelope and a jar of tap water<br/>in the microwave: it steams open, reusable<br/><i>Room25</i>"]:::todo
    TV["Watch Mark Eteer's ad on the TV:<br/>he publishes anything you mail him<br/><i>Room8, Room44</i>"]:::partial
    TYPE["Envelope in the typewriter: type the address<br/><i>Room22</i>"]:::todo
    SAFE --> STEAM
    PANTRY --> STEAM
    STEAM --> TYPE
    TV --> TYPE

    MANUSCRIPT["Wendy takes the manuscript from the desk<br/>and rewrites it at the typewriter<br/><i>Room10, Room22</i>"]:::todo
    PIANO["Syd or Razor play the piano onto the blank tape;<br/>the Green Tentacle hears it and leaves his demo tape<br/><i>Room8, Room16</i>"]:::todo
    LAMP --> PIANO
    UPSTAIRS --> PIANO
    UPSTAIRS --> MANUSCRIPT

    MAILBOX["Contents in the envelope, stamps on it,<br/>into the mailbox, raise the flag;<br/>the doorbell rings with the contract<br/><i>Room2, Room37 publisher</i>"]:::todo
    TYPE --> MAILBOX
    STAMPS --> MAILBOX
    MANUSCRIPT -.-> MAILBOX
    PIANO -.-> MAILBOX
    BOOKDEAL(["book contract for the meteor"]):::todo
    GTDEAL(["recording contract for the Green Tentacle"]):::todo
    MAILBOX --> BOOKDEAL
    MAILBOX --> GTDEAL
    MANUSCRIPT -. "the manuscript" .-> BOOKDEAL
    PIANO -. "the demo tape" .-> GTDEAL

    %% ---------- Weird Ed as an ally ----------
    FILM["Michael: take the film by the bushes; red light on,<br/>door closed, developer in the tray<br/>sponge from Room21, soaked in Room36's spilled developer<br/><i>Room2, Room13 darkroom</i>"]:::todo
    EDALLY["Give Weird Ed his package, then the prints:<br/>'Meet me in the lab in 10 minutes'<br/><i>Room19</i>"]:::todo
    PANTRY --> FILM
    GRATE --> FILM
    UPSTAIRS --> FILM
    PACKAGE --> EDALLY
    FILM --> EDALLY

    %% ---------- Meteor Police ----------
    TUBE["Bernard: take the radio tube from the old radio,<br/>fit it in the radio room's socket<br/><i>Room4, Room15</i>"]:::todo
    POLICE["Read the wanted poster's number,<br/>radio the Meteor Police<br/><i>Room15, Room39</i>"]:::todo
    UPSTAIRS --> TUBE --> POLICE

    %% ---------- The lab ----------
    DUNGEON["Unlock the dungeon door with the old rusty key;<br/>both padlocks with the glowing key;<br/>the inner door with the code<br/><i>Room31, Room32 dungeon</i>"]:::todo
    RUSTY --> DUNGEON
    GLOWING --> DUNGEON
    LABCODE --> DUNGEON
    GARGOYLE --> DUNGEON

    ARREST["The police arrive once the lab is open,<br/>arrest the meteor, drop a badge<br/><i>Room35, Room32</i>"]:::todo
    POLICE --> ARREST
    DUNGEON --> ARREST

    subgraph PAST["Past the Purple Tentacle: any one of these"]
        direction TB
        P_GT{{"The Green Tentacle, given his contract,<br/>is now your bodyguard<br/><i>Room16</i>"}}:::todo
        P_ED{{"Weird Ed storms the lab with you"}}:::todo
        P_BADGE{{"Show him the badge"}}:::todo
        P_BOOK{{"Show him the meteor's book contract"}}:::todo
    end
    GTDEAL --> P_GT
    EDALLY --> P_ED
    ARREST --> P_BADGE
    BOOKDEAL --> P_BOOK

    LAB["Into the lab<br/><i>Room33</i>"]:::todo
    DUNGEON --> LAB
    P_GT -.-> LAB
    P_ED -.-> LAB
    P_BADGE -.-> LAB
    P_BOOK -.-> LAB

    SUIT["Open the locker, wear the radiation suit;<br/>card key in the slot: the meteor room opens<br/><i>Room34 Zom-B-Matic room</i>"]:::todo
    SWITCH["Pull the switch: Sandy is free<br/>the suit soaks up the fireballs<br/><i>Room35 meteor room</i>"]:::todo
    LAB --> SUIT --> SWITCH
    CARDKEY --> SUIT

    subgraph ENDINGS["How the meteor ends up"]
        direction TB
        E_POLICE{{"Arrested by the Meteor Police"}}:::goal
        E_BOOK{{"Show it the book contract:<br/>a famous writer, on a talk show<br/><i>Room38</i>"}}:::goal
        E_EDSEL{{"Pick it up, into the Edsel's trunk,<br/>start the Edsel with the yellow key: into space<br/><i>Room35 to Room30, Room47, Room48</i>"}}:::goal
    end
    SWITCH --> ENDINGS
    ARREST --> E_POLICE
    BOOKDEAL --> E_BOOK
    GTROOM --> E_EDSEL
```

### Where each step comes from

The walkthroughs agree on every step unless the table says otherwise. A **Deluxe source** cell means the step was also checked in Deluxe's own scripts. `RoomN:line` is in `RoomN.ags.txt`, and "global" cites the global script's source line.

| Step | Walkthroughs | Deluxe source |
|---|---|---|
| Green Tentacle: wax fruit, then fruit drinks; he won't take the Pepsi (it makes him burp) | Exodist; Desmecht | |
| Bernard won't share a scene with the Green Tentacle | Exodist | `Room12:87` (he screams and leaves) |
| Old rusty key from the shattering tape | all three | |
| Package race: Ed comes down when the doorbell rings, so a kid waits at the mailbox | all three | |
| Hunk-O-Matic before the grate and the garage door | Desmecht; Exodist | |
| Draining the pool; leaving it drained too long blows up the house; refilling it with a kid at the bottom kills them | all three | |
| Edsel trunk: yellow key, the tools inside | all three | `Room30:257-405` (item 7 opens the trunk, item 22 is the tools) |
| Wires: tools, power **off**, flashlight on | Desmecht; Exodist | `Room24:57-102`: with the power on the kid gets a shock ("YOWL!"); in the dark: "It's kind of dark, but I think I fixed it." |
| The wires power the arcade | none (the walkthroughs never say why) | `Room11:213` and its siblings: every machine says "The power is off." until `Flags.wiresFixed` (AGS flag 208) |
| Phone repair | Desmecht (Bernard) | `Room5:280`: Bernard or Jeff, light on |
| Radio tube and socket | Desmecht; Exodist | `Room4:252`, `Room15:236-275`: Bernard only; everyone else says "I don't know how!" |
| Edna caught on the phone; or caught on purpose so her room is free | all three | |
| Two dimes for the telescope: one from the radio room, one from the piggy bank | Desmecht; Exodist | |
| Steaming the envelope open is only needed for mailing; to get the quarter, just open it | Desmecht (Bernard route opens it directly) | |
| Small key: opens the Meteor Mess coin box, to get the quarter back | CaliMonk | |
| What comes back in the mail | Desmecht | `Room37:11-192`: Wendy's rewritten manuscript gets a book contract; the unedited one is "garbage". The Green Tentacle's demo tape gets him a recording contract; so does a tape of Syd or Razor at the piano, but for them (see "Not in the chart"). The vase tape breaks the publisher's glass; a blank tape is "a joke". |
| Green Tentacle as bodyguard | Desmecht | global 4314-4321: "I'll protect you no matter what!" |
| Weird Ed as ally: package, then the prints | Desmecht | global 4733-4752, 4710-4715 |
| Ruined prints | none | global 4720-4722: "Oh no! You ruined them! … the meteor will take over the world!" |
| Purple Tentacle, book contract | Desmecht (Wendy) | global 5013-5015: "Sorry I bothered you!" |
| Purple Tentacle, badge | Desmecht; Exodist | global 5048: "Your're with the Meteor Police!" |
| Meteor Police: arrive once the lab is unlocked | Desmecht | `Room39` ("Oh, make sure the lab is unlocked."), `Room35:room_b` (the arrest) |
| Meteor room fireballs, radiation suit | Exodist | `Room35:room_c` (`PlayerDies` without the suit, flag 87) |
| Edsel launch: needs the meteor in the trunk, or the Edsel comes back down | Desmecht | `Room30:533-565`, `Room47:room_a` (flag 243 decides: `Room48` or back to the garage) |
| Book-contract ending | Desmecht (Wendy) | `Room38`, global 5905-5909 |
| The codes (Edna's number, the safe, the police radio, the lab) | they all differ between the walkthroughs | random per game; kept in AGS flags 142-146 and passed to `KeyPad` (`Room5:271`, `Room18:179`, `Room15:177`, `Room32:361`) |

## Not in the chart

- **Deaths and game overs:**
  - house explodes: breakers off too long, the pool drained too long, the red button at the bottom of the pool, the self-destruct timer;
  - kid dies: refilling the pool on a kid, opening the microwave on a jar of pool water (radioactive steam), handing Weird Ed his microwaved hamster, the meteor room without the suit;
  - kid dies at the Green Tentacle: showing him a contract for the meteor (global 4337-4338: "You're on IT'S side!"), or a kid's own recording contract (4342-4344: "Thanks alot! I think I'll kill myself! … On second thought...").

  These are the "kill Dave" tools the walkthroughs use to switch the finishing kid.
- **The dungeon:** Edna, Weird Ed and the Purple Tentacle all throw kids in it. The ways out:
  - the old rusty key, from inside;
  - another kid unlocks it from outside;
  - one kid pushes the loose brick while another escapes.

  Edna lets girls go (`Room32:136`).
- **The kid's own recording contract** (Deluxe only, `Room37:142-143`, `Room2:793-802`): a trap, not a route (see above).
- **Optional:**
  - the old batteries in the fridge don't last long enough for the wires;
  - the Pepsi machine and the cold can of Pepsi (`Room34`);
  - the German TV-show easter eggs (`Room51`-`Room53`).
- **Endings by kid:** Desmecht lists alternate endings for each route by killing Dave first. The meteor's fate is the same three; only who does the finish changes.

## Where the port stands

**Scenes with scripts:**
- `Room6` (the second-floor hall): the stairs down to the main hall; the doors to the studio and the music room, and the doorway to Room9; the two wall lamps that light it; the paintings of Fred and Edna.
- `Room7` (the studio): the door to the second-floor hall; the wax fruit, the paint brush and the paint remover, which the brush dips into; the unfinished painting and the sketch, which the dipped brush strips bare; the easel, the crate and the slime.
- `Room24` (the wires room), the pilot: the wires, the light switch, the boarded window, and the hatch to `Room22`.
- `Room1` (the road, where the game starts): the sign, and the way to Room2.
- `Room2` (the front yard): the door mat and key, the locked front door into Room3, the bushes and grating, the doorbell, the address sign, the empty mailbox and its flag, and the way back to Room1.
- `Room3` (the main hall): the front door, both sides sharing its lock; the kitchen door and the door to Room4; the basement door and the loose gargoyle; the clock, the other gargoyle, the vases and the stairs.
- `Room25` (the kitchen): Nurse Edna and her hunt; the doors; the fridge and its five things, which can go back; the microwave, empty; the stove, the faucet, the chainsaw, the flashlight, the knives, the blood and the window.
- `Room4` (the living room): the doors to the main hall and the library; the old radio and its tube; the cabinet and its cassette player, which plays either tape; the chandelier, which the screeching tape shatters, dropping the old rusty key; the windows, the couch, the picture.
- `Room5` (the library): the door to the living room; the two lamps; the phone, broken; the loose panel and the cassette tape behind it; Chuck the plant, the sign, the chair and the staircase.
- `Room26` (the dining room): the doors to the kitchen and the pantry; the turkey and the roast on the table; the candles, the gravy stain and the chairs.
- `Room8` (the music room): the door to the second-floor hall; the Victrola, which plays the old record or the record, whose screech shatters the vase; the cassette recorder, which records the Victrola onto the cassette tape; the old record on the speaker; the vase, the TV (no ad), the piano (no kid can play it yet), its bench and the speaker.
- `Room9` (the hall past Room6's doorway): the doorway back to Room6; the doors to Room10 and Room11 (neither ported); the statue and its plaque; the stairs up to Room12.
- `Room12` (the Green Tentacle's hall): the Green Tentacle, who blocks the way until he's fed and given a drink; the stairs down to Room9; the door to Room13, the lovely plant, the windows and the stairs up (neither Room13 nor Room14 ported).
- `Room27` (the pantry): the door back to the dining room and the locked back door to the pool; the tentacle chow, the canned goods, the fruit drinks and the glass jar, which can go back on the shelves; the bottle of developer, which spills through the grate.

All 36 playable scenes have art and walkboxes.

**On the chart:**
- **Getting in** is green: pull the door mat, take the key, unlock the front door and walk into the hall.
- **The kitchen** is green: Edna waits at the open fridge and hunts the kid who steps in; one who gets away (or is caught) finds her gone, takes the flashlight and opens the fridge for the Pepsi. Her catch sends the kid to the main hall until the dungeon is ported.
- **The chandelier** is green: a tape of the screeching record, recorded in the music room, shatters it and drops the old rusty key. The "Chandelier" debug scenario starts with the tape.
- **The Green Tentacle** is amber: in Room12 he keeps level with the kid and sends back one who walks past him, takes the wax fruit (or seven other foods), then the fruit drinks, and steps aside; he goes to his room once the kid leaves. Room12 is reached through Room6's middle doorway and Room9's stairs, but the way on, up to Room14, isn't ported. The "Green Tentacle" debug scenario starts in Room12 with what he wants.
- **The vase** is amber: with the blank tape recording in the recorder, the record on the Victrola shatters the vase and the tape keeps the screech, but the record is in the Green Tentacle's room (Room16), not ported. The "Vase" debug scenario starts with the tape and the record.
- **The TV** is amber: it switches on with the power, but the ad it leads to (Room44) isn't ported.
- **The library** is green: a lamp lights it enough to read the sign, and the blank cassette tape is behind the loose panel. The room doesn't actually go dark or light up: there's no toggleable lighting yet.
- **The studio** is green: up the stairs and through the second-floor hall, the kid takes the wax fruit and the paint remover, and the paint brush to use it with. With the pantry's fruit drinks, that's all the Green Tentacle wants.
- **The pantry** is green: through the dining room, the kid takes the fruit drinks and the glass jar. The back door to the pool stays locked until the silver key and Room28 are ported.
- **The gargoyle** is amber: pushing it opens the basement door and stepping away shuts it, but only one kid plays, so nobody can walk through, and Room31 isn't ported.
- **The grate** is amber: pulling the bushes and opening the grate play, but only for a trained kid, and nobody can train until Room20 is ported. The open grate leads nowhere until Room36 is.

**A mismatch found writing this:** `Room24.zak`'s header and the port memory say the wires are fixed "with a flashlight once the power's on". Deluxe's source says otherwise (`Room24:57-102`): the item is the **tools** (inventory 22), and the power must be **off**. With the power on, the kid gets a shock. The flashlight only lights the room (flag 198), and without it the fix still works in the dark. So the next Room24 step needs the tools item, not the flashlight.

**What blocks the most:**
- **The breakers, the wires, and the arcade:** the lab code needs the arcade to have power, the power needs the wires, and the wires need a second kid at the fuse box, the Purple Tentacle's visit, and the tools from the garage. That makes Room24, Room31 and Room11 the spine of every route.
- **The top floor:** almost everything goes through the Green Tentacle on the stairs (`Room12`). He needs the studio's wax fruit and the pantry's fruit drinks.
- **Kid-specific steps:** each way past the Purple Tentacle needs a particular kid:
  - the bodyguard: Syd or Razor;
  - Weird Ed: Michael;
  - the badge: Bernard;
  - the book contract: Wendy.

  A first full playthrough to port should pick one kid's route: Bernard's needs no mailing, and Michael's no publisher.
