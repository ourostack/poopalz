// Everything he can say. No line is about not having been, or about how long you were away. {n} is a pal's name.
// A pal's poo never talks, or it would look like the pal had said it: it makes noises, and yours passes on the rest.

extension Show {
    enum Lines {
        /// When you stop on a kind.
        static let land: [PooType: [String]] = [
            .goodOl: [
                "The original. The rest are tribute acts.",
                "No tricks. Just me, doing me.",
                "Vintage. Goes with everything.",
                "If it ain’t broke, flush it.",
                "I was made for this. Literally.",
                "Your usual? Your usual.",
                "Same again. And why not.",
                "They can’t all be fireworks.",
            ],
            .gassy: [
                "That wasn’t me. It’s always me.",
                "Hold on, I’m taking off.",
                "I’m mostly air today.",
                "Don’t light anything.",
                "I weigh nothing. I’m a model.",
            ],
            .baby: [
                "Don’t laugh. I’m fully grown.",
                "I’m not small. I’m far away.",
                "Travel size.",
                "Say one word about my height.",
                "Big things come from… no. Just me.",
            ],
            .brick: [
                "I’m not budging. Ask the plumber.",
                "Built to last. Sadly.",
                "I could hold up a house like this.",
                "Structural.",
                "I’ve been like this since Tuesday.",
            ],
            .perfect: [
                "No notes.",
                "Frame me.",
                "One wipe. ONE.",
                "I’ve peaked. You were there.",
                "Don’t clap. All right, clap.",
            ],
            .watery: [
                "I’m less a poo, more a weather.",
                "I’ve lost my shape. Be kind.",
                "Who left the tap on? Oh.",
                "Pour one out. Literally.",
                "I had plans to be solid.",
            ],
            .coffee: [
                "I CAN HEAR COLOURS.",
                "One sip and I was out the door.",
                "I’m fine. Is it loud? I’m fine.",
                "I’ve named every tile.",
                "Let’s reorganise the cupboards. NOW.",
            ],
            .beer: [
                "Last night was your idea.",
                "I love you, mate. I mean it.",
                "Is the floor doing that, or me?",
                "I’ve texted the plumber. I love him.",
                "Who ordered me chips? Was it me?",
            ],
            .stanky: [
                "Cleared the room. You’re welcome.",
                "Even I’m not breathing in.",
                "I’m told it’s moved next door.",
                "Light a candle. Light them all.",
                "The brush just fainted.",
            ],
            .giant: [
                "Do I look big in this?",
                "They’ll name a street after me.",
                "I can see your house from here.",
                "Budge up.",
                "I’ll need a bigger bowl.",
            ],
            .splash: [
                "Front row gets wet.",
                "I meant to do that.",
                "The water always gets its own back.",
                "Somebody mop my brow. And the floor.",
                "I didn’t fall. I dived.",
            ],
            .spicy: [
                "I can feel my own eyebrows.",
                "A burning bum. Worth it?",
                "Nobody offer me a curry.",
                "Put me out! Put me OUT!",
                "Blow on me. No, don’t.",
            ],
            .explosive: [
                "Nobody look at the ceiling.",
                "I regret nothing. The walls might.",
                "Has anyone seen my hat?",
                "That’s one way to leave a room.",
                "I’d do it again. I might have to.",
            ],
        ]
        /// Going from one kind straight to another.
        static let next: [Pair: String] = [
            Pair(.coffee, .explosive): "Saw that coming. We all did.",
            Pair(.beer, .spicy): "Kebab, was it?",
            Pair(.beer, .watery): "That’s the beer talking.",
            Pair(.baby, .giant): "Look at you! All grown up.",
            Pair(.giant, .baby): "It’s chilly in here, all right?",
            Pair(.brick, .watery): "Make your mind up.",
            Pair(.watery, .brick): "And now, a drought.",
            Pair(.gassy, .splash): "Never trust the wind.",
            Pair(.gassy, .explosive): "Told you it wasn’t just air.",
            Pair(.perfect, .goodOl): "Back to earth, then.",
            Pair(.perfect, .watery): "We had it. We HAD it.",
            Pair(.spicy, .splash): "Ahhh. That’s better.",
            Pair(.stanky, .perfect): "Smelled awful. Looked gorgeous.",
            Pair(.coffee, .beer): "From flat white to flat out.",
            Pair(.beer, .coffee): "Up you get, hero.",
            Pair(.explosive, .perfect): "Miracles do happen.",
            Pair(.explosive, .goodOl): "Phew. Back to normal.",
            Pair(.goodOl, .gassy): "And so it begins.",
            Pair(.goodOl, .explosive): "No warning. Not even a rumble.",
            Pair(.stanky, .giant): "Big AND smelly. The full package.",
            Pair(.giant, .splash): "Well, OBVIOUSLY that would splash.",
            Pair(.baby, .brick): "Same height. More opinions.",
            Pair(.splash, .spicy): "Dry off by the fire.",
            Pair(.coffee, .watery): "That was the oat milk.",
        ]
        /// Turning to a kind with company in.
        static let both: [PooType: [String]] = [
            .gassy: [
                "That was him.",
                "It wasn’t me. It was the guest.",
            ],
            .baby: [
                "Don’t look down on me. Either of you.",
            ],
            .brick: [
                "Go on, knock. Solid, see?",
            ],
            .perfect: [
                "Yes, he’s clapping. Let him.",
            ],
            .coffee: [
                "We’ve had NINE. EACH.",
            ],
            .beer: [
                "One for him, one for me.",
            ],
            .stanky: [
                "We don’t talk about whose this is.",
            ],
            .giant: [
                "Has anyone seen {n}’s? Did I sit on him?",
            ],
            .splash: [
                "Sorry. Sorry. Was that your hair?",
            ],
            .spicy: [
                "Blow, then! Don’t just wave!",
            ],
            .explosive: [
                "Everybody all right? Say your name.",
            ],
        ]
        /// About a pal who's been. One or two per kind, so it works for any pal and any poo.
        static let gossip: [PooType: [String]] = [
            .goodOl: [
                "{n} went. Normal. I was hoping for more.",
                "{n}’s been. A solid, honest effort.",
            ],
            .gassy: [
                "{n} went. Mostly air. Lovely breeze.",
                "{n}’s was all talk.",
            ],
            .baby: [
                "{n} did a tiny one. Be nice.",
                "{n} went. Blink and you’d miss it.",
            ],
            .brick: [
                "{n} laid a brick. We held hands.",
                "{n} went. I felt it through the pipes.",
            ],
            .perfect: [
                "{n} had a perfect one. Unbearable.",
                "{n} did a perfect one. Say well done. Quietly.",
            ],
            .watery: [
                "{n}’s was a splashy one. Send a towel.",
                "{n} went. We won’t discuss it.",
            ],
            .coffee: [
                "{n}’s came in at a run. Didn’t stop.",
                "{n} beat the kettle.",
            ],
            .beer: [
                "{n}’s walked in sideways.",
                "{n}’s needs a sit down and a kebab.",
            ],
            .stanky: [
                "{n} went. Stay back. Stay WAY back.",
                "{n} cleared a room. I respect it.",
            ],
            .giant: [
                "{n} dropped a whopper. I saluted.",
                "{n} went. They’ve named it.",
            ],
            .splash: [
                "{n}’s made a splash. I’m still damp.",
                "{n} went. {n} is drying off.",
            ],
            .spicy: [
                "{n}’s set off the smoke alarm.",
                "{n}’s was a spicy one. I could hear it.",
            ],
            .explosive: [
                "{n}’s went off. I felt the draught.",
                "{n} went. The ceiling’s fine. Mostly.",
            ],
        ]
        static let hello: [Part: [String]] = [
            .morning: [
                "Well hello again… Nice hair.",
                "Morning. Sit anywhere.",
                "Morning. I’ve been up for hours. I’m a poo.",
                "New day. Clean bowl.",
                "Morning! I’ve warmed the seat.",
                "Morning. I’ve already had a bath.",
                "You look lovely. I look like this.",
                "Morning. The brush says nothing.",
            ],
            .day: [
                "Well hello again…",
                "Oh good, it’s you.",
                "Lunch says hi. It’s on its way.",
                "You brought your phone in here. Classy.",
                "Pull up a seat. You’re on it.",
                "I was just talking about you. To a tap.",
                "You again! My favourite.",
                "Quick. Look busy.",
            ],
            .evening: [
                "Evening. Dinner and a show. I’m the show.",
                "Well hello again… Long day?",
                "Evening. I’ve fluffed the loo roll.",
                "How was dinner? I’ll know soon.",
                "Evening. The usual?",
                "You came! I told the brush you’d come.",
                "Evening. I’ve been practising my face.",
                "Sit down. Tell me everything.",
            ],
            .night: [
                "It’s late. One of us should be in bed.",
                "Shh. Bathrooms echo.",
                "Well hello again… at THIS hour?",
                "Don’t put the big light on.",
                "Night shift. Just you and me.",
                "I don’t sleep. I settle.",
                "If you flush, flush gently.",
                "Is that you? Say it’s you.",
            ],
        ]
        static let noises: [Noise: [String]] = [
            .hi: [
                "Hiya!",
                "Ahem.",
                "Ooh.",
            ],
            .poked: [
                "Eep!",
                "Oi!",
                "Meep!",
                "Ooh!",
            ],
            .laugh: [
                "Hee!",
                "Ha!",
                "Snrk.",
            ],
            .heard: [
                "Oi!",
                "Hm!",
                "Oh.",
            ],
            .spun: [
                "Wuh-oh!",
                "Nooo!",
                "Eeee!",
            ],
        ]
        /// What he says about what he has on, and when you poke it.
        static let outfits: [Outfit: (say: String, poke: String)] = [
            .roll: ("New hat. It’s two-ply.", "Mind the hat. It’s absorbent."),
            .shades: ("No photos. Fine. One.", "You’ve smudged them."),
            .tash: ("It’s MISTER Poo today.", "It’s real. Don’t pull it."),
            .cape: ("Captain Number Two, at your service.", "The cape stays on."),
            .plunger: ("Don’t ask how it got there.", "It’s stuck. Give it a tug."),
            .wrap: ("I got carried away with the roll.", "Careful, I’ll unravel."),
            .snorkel: ("I’ve seen the water. I’m ready.", "Blub."),
            .crown: ("The throne’s taken. By me.", "You may kiss the swirl."),
            .bow: ("I dressed up. Did you?", "It’s a clip-on. Tell nobody."),
            .party: ("It’s somebody’s birthday somewhere.", "Hands off till there’s cake."),
            .chef: ("Today’s special? Don’t ask.", "Hygiene rating pending."),
            .pirate: ("Arrr. X marks the pot.", "That’s my good eye."),
            .topHat: ("One doesn’t poo. One retires.", "Mind the monocle."),
            .cowboy: ("This bowl ain’t big enough for two.", "Yee-plop."),
            .headphones: ("Turn it up. I’m on a roll.", "Sorry, can’t hear you."),
            .duck: ("He followed me home from the bath.", "Quack. That was him."),
            .graduate: ("I’ve a degree in number twos.", "That’s Doctor Poo to you."),
            .woolly: ("It’s chilly down there.", "My nan knitted it."),
            .viking: ("I’ve come for the two-ply.", "The horns stay on."),
            .halo: ("Holy… well, you know.", "Bless you. Now wash your hands."),
            .bare: ("No outfit today. Just raw beauty.", "My eyes are up here."),
        ]
        static let poke = [
            "Ooh.",
            "Wash your hands.",
            "You just touched a poo. Think about that.",
            "Left a bit.",
            "Boop received.",
            "Do you do this to your other apps?",
            "Careful, I stain.",
            "Firm but fair.",
            "Still warm.",
            "That’s my good side.",
            "Again.",
            "I felt that in my swirl.",
            "Squishy, aren’t I?",
            "You rang?",
            "This is how rumours start.",
            "I’m ticklish there. And there.",
        ]
        static let eye = [
            "My EYE.",
            "That’s my good one.",
            "I was using that.",
        ]
        static let hair = [
            "Mind the hair.",
            "That swirl took me all morning.",
            "It’s natural. Hands off.",
        ]
        static let back = [
            "Did you miss me? Say yes.",
            "I forgot I live here.",
            "I only came back for the lighting.",
        ]
        static let pull = [
            "I go back to normal. Usually.",
            "That’s fibre, that is.",
            "LET GO. Thank you.",
            "I’m a poo, not a toffee.",
        ]
        static let dizzy = [
            "Which way up am I?",
            "I’ve seen things.",
            "Is it still going?",
            "Again! No. Wait. Again!",
            "I can see my own legs. All six.",
            "Who’s driving this thing?",
        ]
        static let tour = [
            "All 13 in one go. What a tour.",
            "Round the world in 13 poos.",
        ]
        static let idle = [
            "What am I tomorrow? Not telling.",
            "Take your time. I’m only a poo.",
            "I’ve counted the slices. Still 13.",
            "Staring contest? I’m winning.",
            "My leg’s gone to sleep. I’m jealous.",
            "Fine. I’ll do my own show. Ta-da.",
            "You’re reading the shampoo bottle, aren’t you?",
            "I’ll just stand here. In a wheel.",
            "It’s all right. I love silence. I hate silence.",
        ]
        static let firstOf2027 = "First one of 2027. No pressure. Well, some."
        static let hint = [
            "You can poke me, you know.",
            "Go on. Spin me. Properly.",
        ]
        static let wake = [
            "I wasn’t asleep. I was settling.",
            "Five more minutes.",
            "Is it my turn? Am I on?",
        ]
        /// The story of him and the toilet brush, one line a day, in order. It only moves on when you open the app, so nobody misses any.
        static let brush = [
            "The toilet brush was looking at me again.",
            "I said hello to the brush. Nothing. Rude.",
            "The brush has moved. Two inches. Closer.",
            "I’ve named the brush Colin. It helps.",
            "Colin’s been talking to the bleach. About me.",
            "Me and Colin had words. Mostly mine.",
            "I wrote Colin a letter. He swept it up.",
            "Colin’s got a new holder. Thinks he’s it.",
            "Somebody used Colin today. He’s gone quiet.",
            "I asked if he was all right. He wept. Or dripped.",
            "Turns out Colin’s scared of the flush too.",
            "We did a crossword. Colin did the downs.",
            "I told Colin you’re my favourite. He nodded.",
            "Colin’s asleep. Keep your voice down.",
            "Big news. Colin waved.",
        ]
        static let waits = "No signal. It’s coming down with me."
        /// It's taking a while, and he doesn't know yet if it'll get there.
        static let sending = ["Still going. Long pipe.", "Nearly there. Slow plumbing.", "Any second now.", "It’s in there somewhere."]
        static let sent = [
            "High five! Wash it first.",
            "And it’s gone. They’ll never be the same.",
            "Take a poo. Send a poo. Laugh at poo.",
            "Delivered. No box.",
            "That’s what pals are for.",
            "I’d like to thank the bowl.",
            "Beautiful. I’m welling up.",
            "I’ll remember that one fondly.",
            "Off it goes. They grow up so fast.",
            "You and me. What a team.",
            "I’d follow you anywhere. Down, mostly.",
        ]
        static let logged = [
            "Logged. Our little secret.",
            "Filed under Art.",
            "Just you, me and the bowl.",
            "One for the memoirs.",
            "Between us and the pipes.",
            "I won’t tell. The tap might.",
            "In the book it goes.",
            "Lovely. I’d frame it.",
            "The brush saw. I’ll deal with him.",
        ]
        static let warn = [
            "RED ALERT. Tell my story.",
            "Clear the hallway! CLEAR IT!",
            "This is not a drill.",
            "Out of the way! He’s got a face on!",
            "Hold the door. HOLD THE DOOR.",
        ]
        static let write = [
            "Go on. Be funny.",
            "I’m not looking. I’m looking.",
        ]
        static let wrote = [
            "I’d read that.",
            "Bold. Very bold.",
            "Shakespeare never did poos.",
        ]
        static let dice = [
            "Ooh, better.",
            "That’s the one.",
            "I’d have said bum.",
            "I’d laugh. I have laughed.",
            "No. Go back. No, it’s fine.",
        ]
        /// A pal's poo has been poked.
        static let guest = [
            "That’s {n}’s. Don’t poke the guests.",
            "{n}’s one bruises easily.",
            "He’s shy. {n} isn’t.",
        ]
        /// What he shouts when Colin really is there, and sometimes when he isn't.
        static let seesBrush = "I CAN SEE THE BRUSH!"
        static let fly = [
            "Wheeeeee!",
            "WAAAAAAH!",
            "Not again not again not agaaain!",
            seesBrush,
            "FASTER! No! FASTER!",
        ]
        static let run = [
            "Oi oi oi oi oi!",
            "My little legs!",
            "Where are we GOING?",
        ]
        static let quiet = [
            "Just us two today. Cosy.",
            "So quiet I can hear my own swirl.",
        ]
        static let heSays = [
            "He says hi. He says it a lot.",
            "He says I’m the tall one.",
            "He wants to know who does your tiles.",
            "He says he likes your thumb.",
            "I can’t repeat that.",
            "He says you’ve got kind eyes.",
            "He asked if I’m single.",
        ]
        static let company = [
            "Say something. It’s gone quiet.",
            "We’re fine. We’re just standing here.",
            "Do we think he’s stopping for tea?",
            "Two of us in here, and no window.",
            "He’s been before. I can tell.",
        ]
        static let bye = [
            "Bye! Mind the step.",
            "Give {n} my love.",
            "Lovely. He never stops talking.",
            "Bye! …I thought he’d never go.",
        ]
        static let missed = [
            "Where did he go? Was I snoring?",
            "He left? Without saying bye?",
        ]
        static let hide = [
            "Behind me. BEHIND ME. I’ll handle this.",
        ]
        static let scared = [
            "Now look. You’ve frightened {n}’s off.",
            "That was a GUEST.",
        ]
        static let guestPulled = [
            "Put him back how you found him.",
            "{n} will want that the same shape.",
        ]
        static let climb = [
            "Refreshing.",
            "It’s brisk down there.",
            "I’ve seen things.",
            "Is there a towel? No? Fine.",
            "Straight back up. Like a boomerang.",
        ]
    }
}
