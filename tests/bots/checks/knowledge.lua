-- Checks Of What The Brain Reads About Abilities And Items: Against What People Read In The Same Definitions, And Against What Happens In A Match

local object = getfenv(0).object
local checks = object.checks
local checking = object.checking
local Expect, WaitFor, Replace, ClearMap, GetBots, GetHeroID = checking.Expect, checking.WaitFor, checking.Replace, checking.ClearMap, checking.GetBots, checking.GetHeroID

-- What The Abilities Of The Checks' Five Heroes Do, And Some Abilities And Items Of Other Kinds, Read From Their Definitions By Hand; A Number Alone Holds For Every Level, And The Order Of The Effects Means Nothing; "with" Is A Modifier With Which The Ability Is Read
local knownAbilities = {
    -- An Area Which Slows Less And Less
    Ability_Frosty1 = {
        use = 'position', targets = 'enemy_units', levels = 4,
        cooldown = { 15000, 14000, 13000, 12000 }, manaCost = { 100, 120, 140, 160 }, range = 600, castTime = 540, castActionTime = 300,
        effects = {
            { kind = 'damage', on = 'area', around = 'target', radius = 400, delay = 0, amount = { 110, 170, 190, 210 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'target', radius = 400, delay = 0, duration = { 3000, 3500, 4000, 4500 }, slow = { 0.25, 0.3, 0.35, 0.4 }, slowAtEnd = 0, weakens = { attackspeed = -0.2 } }
        }
    },
    -- A State That Lasts Longer With Each Level, And Damages All The While; On Creeps, It Would Last Ten Seconds
    Ability_Frosty2 = {
        use = 'unit', targets = 'enemy_units', levels = 4,
        cooldown = 10000, manaCost = { 130, 140, 150, 160 }, range = 550, castTime = 540, castActionTime = 300,
        effects = {
            { kind = 'state', on = 'target', delay = 0, duration = 100, disables = { stunned = true } },
            { kind = 'state', on = 'target', delay = 0, duration = { 1500, 2000, 2500, 3000 }, disables = { immobilised = true, disarmed = true }, weakens = { revealed = true } },
            { kind = 'damage', on = 'target', delay = 0, duration = { 1500, 2000, 2500, 3000 }, amount = { 127.5, 170, 212.5, 255 }, type = 'Magic' }
        }
    },
    -- An Aura
    Ability_Frosty3 = {
        use = 'passive', levels = 4,
        effects = {
            { kind = 'state', on = 'self', trigger = 'always', delay = 0, strengthens = { manaregen = 1 } },
            { kind = 'state', on = 'allies', trigger = 'always', around = 'self', radius = 9999, delay = 0, strengthens = { maxmana = { 25, 50, 75, 100 }, manaregen = { 0.5, 1, 1.5, 2 } } }
        }
    },
    -- Channelled, With Many Small Areas At Random Places Around The Hero, Of Which Each Quarter Has Its Own
    Ability_Frosty4 = {
        use = 'self', targets = 'enemy_units', levels = 3,
        cooldown = { 120000, 105000, 90000 }, manaCost = { 200, 300, 400 }, castTime = 0, castActionTime = 0, channelTime = 5000,
        effects = {
            { kind = 'state', on = 'area', around = 'self', radius = 700, delay = 0, duration = 1000, areaDuration = 5000, slow = 0.25, weakens = { attackspeed = -0.25 } },
            { kind = 'damage', on = 'area', around = 'self', radius = 1050, delay = 0, duration = 4800, hits = 13, amount = 0, type = 'Magic', unknown = { amount = { hits = { 75, 100, 125 } } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 1050, delay = 100, duration = 4800, hits = 13, amount = 0, type = 'Magic', unknown = { amount = { hits = { 75, 100, 125 } } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 1050, delay = 200, duration = 4800, hits = 13, amount = 0, type = 'Magic', unknown = { amount = { hits = { 75, 100, 125 } } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 1050, delay = 300, duration = 4400, hits = 12, amount = 0, type = 'Magic', unknown = { amount = { hits = { 75, 100, 125 } } } }
        }
    },
    -- A Projectile To A Place, Where An Area Stays; Towers Would Be Damaged Only Once
    Ability_FlintBeastwood1 = {
        use = 'position', targets = 'enemy_units_and_towers', levels = 4,
        cooldown = 10000, manaCost = 120, range = 1000, castTime = 800, castActionTime = 300,
        effects = {
            { kind = 'damage', on = 'area', around = 'target', radius = 300, speed = 2200, delay = 0, amount = { 25, 50, 75, 100 }, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'target', radius = 300, speed = 2200, delay = 0, duration = 2000, amount = { 50, 100, 150, 200 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'target', radius = 300, speed = 2200, delay = 0, duration = 1500, areaDuration = 6000, slow = { 0.15, 0.2, 0.25, 0.3 } },
            { kind = 'sight', on = 'area', around = 'target', radius = 800, speed = 2200, delay = 0, duration = 6000 }
        }
    },
    -- Passive, With A Chance That Is Drawn When The Attack Starts And Asked For When It Hits
    Ability_FlintBeastwood2 = {
        use = 'passive', levels = 4, unread = { 'setattackprojectile' },
        effects = {
            { kind = 'state', on = 'target', trigger = 'attack', condition = 'accumulator eq 1', delay = 0, duration = { 50, 100, 150, 200 }, disables = { stunned = true } },
            { kind = 'damage', on = 'target', trigger = 'attack', condition = 'accumulator eq 1', delay = 0, amount = { 5.28, 11.22, 17.16, 23.1 }, type = 'Physical' }
        }
    },
    -- Passive, With An Aura Whose Attacks Miss Less Often, For Which There Is No Kind Of Effect
    Ability_FlintBeastwood3 = {
        use = 'passive', levels = 4, unread = { 'setvalue' },
        effects = {
            { kind = 'state', on = 'self', trigger = 'always', delay = 0, strengthens = { attackrange = { 75, 150, 225, 300 } } }
        }
    },
    -- A Projectile Once It Was Channelled
    Ability_FlintBeastwood4 = {
        use = 'unit', targets = 'enemy_nonboss_units', levels = 3,
        cooldown = { 20000, 18000, 16000 }, manaCost = { 150, 250, 350 }, range = { 2000, 2500, 3000 }, castTime = 1900, castActionTime = 0, channelTime = 1700,
        effects = {
            { kind = 'sight', on = 'area', around = 'target', radius = 1800, delay = 0, duration = 1700 },
            { kind = 'state', on = 'target', speed = 2500, delay = 1700, duration = 200, disables = { stunned = true } },
            { kind = 'damage', on = 'target', speed = 2500, delay = 1700, amount = { 350, 525, 700 }, type = 'Magic' }
        }
    },
    -- A Line Along Which The Hero Itself Moves
    Ability_Magmar1 = {
        use = 'unit', targets = 'all_other_units', levels = 4,
        cooldown = 12000, manaCost = { 110, 120, 130, 140 }, range = { 400, 500, 600, 700 }, castTime = 100, castActionTime = 0,
        effects = {
            { kind = 'move', on = 'self', speed = 3000, delay = 0 },
            { kind = 'state', on = 'self', delay = 0, duration = 550, disables = { stunned = true, disarmed = true }, strengthens = { invulnerable = true } },
            { kind = 'state', on = 'line', around = 'self', radius = 145, speed = 3000, delay = 0, duration = 500, disables = { stunned = true } },
            { kind = 'state', on = 'line', around = 'self', radius = 145, speed = 3000, delay = 450, duration = 1650, disables = { stunned = true } },
            { kind = 'damage', on = 'line', around = 'self', radius = 145, speed = 3000, delay = 450, amount = { 100, 160, 220, 280 }, type = 'Magic' }
        }
    },
    -- An Area That Goes With The Hero, Who Cannot Be Seen, And Whom Projectiles In Flight No Longer Find
    Ability_Magmar2 = {
        use = 'self', targets = 'nonneutral_enemy_units', levels = 4, unread = { 'dispelonaction' },
        cooldown = { 40000, 30000, 20000, 10000 }, manaCost = { 60, 50, 40, 30 }, castTime = 0, castActionTime = 0, channelTime = 60000,
        effects = {
            { kind = 'disjoint', on = 'self', delay = 0 },
            { kind = 'state', on = 'self', delay = 0, duration = { 600, 900, 1200, 1500 }, areaDuration = 60000, strengthens = { stealthtype = 'hero' } },
            { kind = 'damage', on = 'area', around = 'self', radius = 450, delay = 0, duration = 60000, amount = { 1800, 3000, 4200, 5400 }, type = 'Magic' }
        }
    },
    -- Can Be Switched Off, But Is On Once It Is Learned; What The Hero Attacked Explodes When It Dies
    Ability_Magmar3 = {
        use = 'self', levels = 4,
        cooldown = 1000, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'target', radius = 400, trigger = 'attack', condition = 'ondeath', isByDeath = true, delay = 0, amount = { 90, 130, 170, 210 }, type = 'Magic' }
        }
    },
    -- An Area With A Delay, Which Grows While It Hits Again And Again
    Ability_Magmar4 = {
        use = 'self', targets = 'enemy_units', levels = 3,
        cooldown = { 140000, 120000, 100000 }, manaCost = { 175, 250, 325 }, castTime = 250, castActionTime = 250, channelTime = 2000,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = { 550, 675, 725 }, radiusAtStart = 300, delay = 2000, duration = { 1750, 2450, 3150 }, hits = { 6, 8, 10 }, amount = { 660, 880, 1100 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'self', radius = { 550, 675, 725 }, radiusAtStart = 300, delay = 2000, duration = 3000, areaDuration = { 1750, 2450, 3150 }, slow = 0.3 }
        }
    },
    -- Has Its Disarming End With The Jump, And Not After A Time; It Also Counts As An Attack For Another Ability, Which Does Something With The Fourth
    Ability_Predator1 = {
        use = 'unit', targets = 'enemy_units', levels = 4, unread = { 'onrefresh' },
        cooldown = { 16000, 14000, 12000, 10000 }, manaCost = { 90, 100, 110, 120 }, range = 650, castTime = 700, castActionTime = 300,
        effects = {
            { kind = 'state', on = 'self', delay = 0, duration = 0, disables = { disarmed = true }, unknown = { duration = { removal = false } } },
            { kind = 'move', on = 'self', speed = 1500, delay = 0 },
            { kind = 'state', on = 'target', speed = 1500, impactDistance = 120, delay = 0, duration = 2000, disables = { restrained = true } },
            { kind = 'state', on = 'target', speed = 1500, impactDistance = 120, delay = 0, duration = { 2000, 3000, 4000, 5000 }, slow = 0.4 },
            { kind = 'damage', on = 'target', speed = 1500, impactDistance = 120, delay = 0, amount = { 75, 125, 175, 225 }, type = 'Magic' }
        }
    },
    -- Strengthens The Hero Itself
    Ability_Predator2 = {
        use = 'self', levels = 4,
        cooldown = 16000, manaCost = 75, castTime = 100, castActionTime = 0,
        effects = {
            { kind = 'dispel', on = 'self', delay = 0, removes = 'StatusDebuff' },
            { kind = 'state', on = 'self', delay = 0, duration = { 3750, 4500, 5250, 6000 }, strengthens = { armor = { 3, 6, 9, 12 }, immunitytype = 'MagicImmunity1' } }
        }
    },
    -- Passive, And Worked Out From The Health Of The Target
    Ability_Predator3 = {
        use = 'passive', levels = 4,
        effects = {
            { kind = 'heal', on = 'self', trigger = 'attack', delay = 0, amount = 0, unknown = { amount = { target_health = { 0.02, 0.04, 0.06, 0.08 } } } },
            { kind = 'damage', on = 'target', trigger = 'attack', delay = 0, amount = 0, type = 'Physical', unknown = { amount = { target_health = { 0.02, 0.04, 0.06, 0.08 } } } }
        }
    },
    -- Passive, And Begins With The Fourth Attack; Whoever Hits The Same Target Then Is Strengthened Too
    Ability_Predator4 = {
        use = 'passive', levels = 3,
        effects = {
            { kind = 'state', on = 'target', trigger = 'attack', condition = 'charges ge 4', delay = 0, duration = 8000, weakens = { armor = { -2, -4, -6 } } },
            { kind = 'state', on = 'self', trigger = 'attack', condition = 'charges ge 4', delay = 0, duration = 4250, strengthens = { attackspeed = { 0.25, 0.5, 0.75 }, movespeedmultiplier = 0.2 } },
            { kind = 'state', on = 'allies', trigger = 'hit', condition = 'charges ge 4', delay = 0, duration = 3500, strengthens = { attackspeed = { 0.25, 0.5, 0.75 }, movespeedmultiplier = 0.2 } }
        }
    },
    -- An Area That Moves Away From The Hero, With A Speed That Follows From The Range
    Ability_WitchSlayer1 = {
        use = 'unit', targets = 'all_other_units', levels = 4,
        cooldown = 12000, manaCost = { 100, 120, 140, 160 }, range = 500, castTime = 500, castActionTime = 300,
        effects = {
            { kind = 'state', on = 'line', around = 'self', radius = 150, length = 800, speed = 1600, delay = 0, duration = 570, disables = { stunned = true } },
            { kind = 'state', on = 'line', around = 'self', radius = 150, length = 800, speed = 1600, delay = 520, duration = { 800, 1200, 1600, 2000 }, disables = { stunned = true } },
            { kind = 'damage', on = 'line', around = 'self', radius = 150, length = 800, speed = 1600, delay = 520, amount = { 100, 160, 210, 260 }, type = 'Magic' }
        }
    },
    -- A State That Takes Almost Everything From Its Target, Even Its Evasion, For Which There Is No Kind Of Effect
    Ability_WitchSlayer2 = {
        use = 'unit', targets = 'enemy_units', levels = 4, unread = { 'setvalue' },
        cooldown = { 25000, 21000, 17000, 13000 }, manaCost = { 90, 120, 150, 180 }, range = 500, castTime = 850, castActionTime = 0,
        effects = {
            { kind = 'dispel', on = 'target', delay = 0, removes = 'StatusStealth' },
            { kind = 'state', on = 'target', delay = 0, duration = { 2000, 2500, 3000, 3500 }, slow = 1, disables = { silenced = true, disarmed = true, perplexed = true, restrained = true } },
            { kind = 'interrupt', on = 'target', delay = 0 }
        }
    },
    -- Moves Mana As Long As It Is Channelled
    Ability_WitchSlayer3 = {
        use = 'unit', targets = 'enemy_mana_units', levels = 4, unread = { 'channelrange', 'resetcooldown' },
        cooldown = { 17000, 14000, 11000, 8000 }, manaCost = 10, range = 700, castTime = 850, castActionTime = 300, channelTime = 4000,
        effects = {
            { kind = 'mana', on = 'target', delay = 0, duration = 4000, amount = { -100, -200, -300, -400 } },
            { kind = 'mana', on = 'self', delay = 0, duration = 4000, amount = { 100, 200, 300, 400 } }
        }
    },
    -- For An Ally, Who Cannot Act But Heals And Takes Less Damage; Used Again, It Ends
    Ability_Monarch2 = {
        use = 'unit', targets = 'willing_ally_heroes', levels = 4,
        cooldown = 16000, manaCost = { 100, 105, 110, 115 }, range = 700, castTime = 600, castActionTime = 100,
        effects = {
            { kind = 'state', on = 'target', delay = 0, duration = 3000, disables = { immobilised = true, disarmed = true }, weakens = { revealed = true } },
            { kind = 'state', on = 'target', delay = 0, duration = 3000, strengthens = { incomingdamagemultiplier = { -0.35, -0.45, -0.55, -0.65 } } },
            { kind = 'heal', on = 'target', delay = 0, amount = 90 },
            { kind = 'heal', on = 'target', delay = 0, duration = 3000, amount = { 45, 90, 120, 150 } }
        }
    },
    -- Summons Two Units That Stay Until They Are Killed
    Ability_WolfMan1 = {
        use = 'self', levels = 4,
        cooldown = 30000, manaCost = 100, castTime = 1000, castActionTime = 500,
        effects = {
            { kind = 'summon', on = 'self', delay = 0, unit = 'Pet_WolfMan_Ability1', count = 1, duration = 0, unknown = { duration = { removal = false } } },
            { kind = 'summon', on = 'self', delay = 0, unit = 'Pet_WolfMan_Ability1', count = 1, duration = 0, unknown = { duration = { removal = false } } }
        }
    },
    -- A Projectile And Nothing Else
    Ability_WitchSlayer4 = {
        use = 'unit', targets = 'enemy_units', levels = 3,
        cooldown = { 120000, 85000, 50000 }, manaCost = { 180, 340, 500 }, range = 700, castTime = 850, castActionTime = 300,
        effects = {
            { kind = 'damage', on = 'target', speed = 3000, delay = 0, amount = { 550, 750, 950 }, type = 'Magic' }
        }
    },
    -- A Jump Whose Last State Does Everything When It Ends, Which Is At Once; The Burning Has The Level Of Another Ability
    Ability_Apex1 = {
        use = 'position', targets = 'enemy_units', levels = 4,
        cooldown = 12000, manaCost = { 65, 80, 95, 110 }, range = 600, castTime = 300, castActionTime = 200,
        effects = {
            { kind = 'move', on = 'self', speed = 2200, delay = 0 },
            { kind = 'state', on = 'self', delay = 0, duration = 0, disables = { stunned = true }, unknown = { duration = { removal = false } } },
            { kind = 'damage', on = 'line', around = 'self', radius = 140, speed = 2200, condition = 'ability_level gt 0', delay = 0, duration = 4000, amount = { 36, 72, 108, 144 }, type = 'Magic', unknown = { level = { ability_level = false } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 350, speed = 2200, delay = 0, amount = 0, type = 'Physical', unknown = { amount = { source_attackdamage = { 1, 1.4, 1.8, 2.2 } } } }
        }
    },
    -- A Projectile That Jumps On To Others With A Projectile Of The Same Kind, Which Is Not Told
    Ability_DiseasedRider4 = {
        use = 'unit', targets = 'nonstealth_enemy_units', levels = 3, unread = { 'repetition' },
        cooldown = { 100000, 80000, 60000 }, manaCost = { 200, 350, 500 }, range = 750, castTime = 1100, castActionTime = 400,
        effects = {
            { kind = 'state', on = 'target', delay = 0, duration = 100, disables = { stunned = true } },
            { kind = 'state', on = 'target', speed = 900, delay = 0, duration = 3000, slow = 0.3 },
            { kind = 'damage', on = 'target', speed = 900, delay = 0, amount = { 280, 370, 460 }, type = 'Magic' }
        }
    },
    -- An Area For Enemies And For The Hero, But For Nobody Else; The Hero's Attacks Do Some Of The Same
    Ability_Accursed3 = {
        use = 'self', levels = 4,
        cooldown = { 24000, 22000, 20000, 18000 }, manaCost = 60, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = 400, delay = 0, duration = 4000, amount = { 40, 80, 120, 160 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'self', radius = 400, delay = 0, duration = 2000, areaDuration = 4000, slow = { 0.05, 0.1, 0.15, 0.2 }, unknown = { level = { ability_level = false } } },
            { kind = 'state', on = 'allies', trigger = 'hit', within = 2000, delay = 0, duration = 4500, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = 0.1 }, unknown = { level = { ability_level = false } } },
            { kind = 'heal', on = 'self', delay = 0, duration = 4000, amount = { 32, 48, 64, 80 }, unknown = { amount = { source_maxhealth = { 0.016, 0.024, 0.032, 0.04 } } } },
            { kind = 'state', on = 'self', delay = 0, duration = 4500, areaDuration = 4000, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = 0.1 }, unknown = { level = { ability_level = false } } },
            { kind = 'state', on = 'target', trigger = 'attack', delay = 0, duration = 2000, slow = { 0.05, 0.1, 0.15, 0.2 } },
            { kind = 'state', on = 'allies', trigger = 'hit', delay = 0, duration = 4500, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = 0.1 } },
            { kind = 'state', on = 'self', trigger = 'attack', delay = 0, duration = 4500, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = 0.1 } }
        }
    },
    -- For All Allied Heroes; What It Does To The Hero's Own Creeps Is Not Told
    Ability_Ophelia4 = {
        use = 'self', targets = 'ally_heroes', levels = 3,
        cooldown = 120000, manaCost = { 200, 300, 400 }, castTime = 800, castActionTime = 300,
        effects = {
            { kind = 'heal', on = 'allies', around = 'self', radius = math.huge, delay = 0, amount = { 200, 300, 400 } }
        }
    },
    -- What Dies Soon After It Explodes, Which Hits Those Around It And Not The Hero's Friends
    Ability_DiseasedRider1 = {
        use = 'unit', targets = 'enemy_units', levels = 4,
        cooldown = 8000, manaCost = { 125, 150, 175, 200 }, range = 600, castTime = 1100, castActionTime = 400,
        effects = {
            { kind = 'damage', on = 'target', delay = 0, amount = { 120, 190, 260, 330 }, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'target', radius = 200, isForOthers = true, delay = 0, amount = { 75, 100, 125, 150 }, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'target', radius = 200, isForOthers = true, condition = 'ondeath', isByDeath = true, within = 50, delay = 0, amount = { 75, 100, 125, 150 }, type = 'Magic' },
            { kind = 'state', on = 'target', delay = 0, duration = { 2500, 3000, 3500, 4000 }, slow = 0.3 },
            { kind = 'state', on = 'area', around = 'target', radius = 200, isForOthers = true, delay = 0, duration = { 2500, 3000, 3500, 4000 }, slow = 0.3 }
        }
    },
    -- Shoots Again And Again At One Of The Enemies Around The Hero
    Ability_CorruptedDisciple4 = {
        use = 'self', targets = 'nonboss_visible_enemy_units', levels = 3,
        cooldown = { 80000, 70000, 60000 }, manaCost = 100, castTime = 1000, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = 525, targetCount = 1, speed = 2200, delay = 0, amount = { 37.5, 50, 62.5 }, type = 'Physical' },
            { kind = 'state', on = 'area', around = 'self', radius = 525, targetCount = 1, speed = 2200, delay = 0, duration = 3000, weakens = { armor = 0 }, unknown = { armor = { charges = -1 } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 525, targetCount = 1, speed = 2200, delay = { 800, 700, 600 }, hits = { 25, 28, 33 }, duration = { 19200, 18900, 19200 }, amount = { 937.5, 1400, 2062.5 }, type = 'Physical' },
            { kind = 'state', on = 'area', around = 'self', radius = 525, targetCount = 1, speed = 2200, delay = { 800, 700, 600 }, hits = { 25, 28, 33 }, interval = { 800, 700, 600 }, duration = 3000, weakens = { armor = 0 }, unknown = { armor = { charges = -1 } } }
        }
    },
    -- Turns Everybody Around A Place, Hurts Only The Enemies Among Them, And Throws Them Out
    Ability_Moira4 = {
        use = 'position', targets = 'enemy_units', levels = 3, unread = { 'expirestate', 'pauseunit', 'unselectable' },
        cooldown = { 100000, 90000, 80000 }, manaCost = { 175, 225, 275 }, range = 550, castTime = 1000, castActionTime = 200,
        effects = {
            { kind = 'sight', on = 'area', around = 'target', radius = 350, delay = 0, duration = 4000 },
            { kind = 'push', on = 'area', isForAll = true, around = 'target', radius = 400, radiusAtStart = 150, areaDuration = 4000, isOnce = true, delay = 0, amount = 0, unknown = { amount = { distance = false } } },
            { kind = 'state', on = 'area', isForAll = true, around = 'target', radius = 400, radiusAtStart = 150, delay = 0, duration = 4000, disables = { stunned = true, silenced = true, disarmed = true, perplexed = true }, strengthens = { invulnerable = true }, unknown = { duration = { removal = false } } },
            { kind = 'damage', on = 'area', around = 'target', radius = 400, radiusAtStart = 150, areaDuration = 4000, delay = 4000, amount = { 200, 300, 400 }, type = 'Magic', unknown = { delay = { removal = false } } },
            { kind = 'push', on = 'area', isForAll = true, isPerSecond = true, around = 'target', radius = 400, delay = 4000, amount = 0, unknown = { amount = { distance = false, random = false } } },
            { kind = 'state', on = 'area', around = 'target', radius = 400, delay = 4000, duration = 2500, slow = 0.35 },
            { kind = 'state', on = 'allies', around = 'target', radius = 400, delay = 4000, duration = 2500, strengthens = { movespeedmultiplier = 0.35 } }
        }
    },
    -- A Chain That Only Hurts On Its Way Back To The Hero, Which Is As Long As The Way Out
    Ability_Prisoner1 = {
        use = 'position', targets = 'enemy_nonboss_units', levels = 4, unread = { 'kill', 'units: enemy_voodoopuppet' },
        cooldown = 14000, manaCost = { 110, 120, 130, 140 }, range = 1000, castTime = 1000, castActionTime = 300,
        effects = {
            { kind = 'damage', on = 'line', around = 'target', radius = 110, speed = 1600, delay = 650, amount = { 100, 180, 260, 340 }, type = 'Physical' },
            { kind = 'push', on = 'line', around = 'target', radius = 110, speed = 1600, delay = 650, amount = 0, unknown = { amount = { distance = false } } },
            { kind = 'state', on = 'line', around = 'target', radius = 110, speed = 1600, delay = 650, duration = 0, disables = { stunned = true, immobilised = true }, unknown = { duration = { removal = false } } },
            { kind = 'state', on = 'line', around = 'target', radius = 110, speed = 1600, delay = 650, duration = 1000, slow = 0.8, slowAtEnd = 0, unknown = { delay = { removal = false } } }
        }
    },
    -- A Line That Ends Its Width Before The Range, From Which Everybody Is Drawn To The Hero; Another Ability Makes Their Attacks Weaker
    Ability_Kane1 = {
        use = 'position', targets = 'enemy_nonboss_units', levels = 4, unread = { 'setvalue' },
        cooldown = { 16000, 14000, 12000, 10000 }, manaCost = { 90, 100, 110, 120 }, range = 440, castTime = 800, castActionTime = 150,
        effects = {
            { kind = 'state', on = 'line', around = 'self', radius = 110, length = 330, delay = 0, duration = 100, disables = { stunned = true } },
            { kind = 'damage', on = 'line', around = 'self', radius = 110, length = 330, delay = 0, amount = { 110, 185, 260, 335 }, type = 'Physical' },
            { kind = 'push', on = 'line', around = 'self', radius = 110, length = 330, delay = 100, amount = 0, unknown = { amount = { distance = false } } },
            { kind = 'state', on = 'line', around = 'self', radius = 110, length = 330, delay = 100, duration = 0, disables = { stunned = true }, unknown = { duration = { removal = false } } },
            { kind = 'state', on = 'line', around = 'self', radius = 110, length = 330, delay = 100, duration = 4000, slow = 0.2, unknown = { delay = { removal = false } } },
            { kind = 'state', on = 'self', delay = 0, duration = 300, disables = { stunned = true } }
        }
    },
    -- Hurts Each One That It Meets A Little Less Than The One Before
    Ability_Aluna2 = {
        use = 'position', targets = 'enemy_units', levels = 4,
        cooldown = 10000, manaCost = { 110, 120, 130, 140 }, range = 1700, castTime = 800, castActionTime = 750,
        effects = {
            { kind = 'sight', on = 'area', around = 'self', radius = 800, delay = 0, duration = 600 },
            { kind = 'damage', on = 'line', around = 'self', radius = 125, length = 1700, speed = 3000, delay = 0, amount = { 150, 220, 290, 360 }, type = 'Magic', unknown = { amount = { param = false } } }
        }
    },
    -- Is An Attack Itself, Whose Damage Comes With The Rest
    Ability_Arachna1 = {
        use = 'unit', targets = 'enemy_units', levels = 4, unread = { 'setvalue' },
        cooldown = 0, manaCost = 15, range = 575, castTime = 1000, castActionTime = 200,
        effects = {
            { kind = 'damage', on = 'target', speed = 1200, delay = 0, amount = 0, type = 'Physical', unknown = { amount = { source_attackdamage = 1 } } },
            { kind = 'state', on = 'target', speed = 1200, delay = 0, duration = 2000, slow = { 0.15, 0.25, 0.35, 0.45 }, weakens = { attackspeed = { -0.15, -0.25, -0.35, -0.45 } } },
            { kind = 'damage', on = 'target', speed = 1200, delay = 0, duration = 2000, amount = { 20, 40, 60, 80 }, type = 'Magic' }
        }
    },
    -- An Item That Slows With Each Attack, But Half As Much For A Hero That Shoots
    Item_Strength6 = {
        use = 'passive', levels = 1,
        effects = {
            { kind = 'state', on = 'self', trigger = 'always', delay = 0, strengthens = { damage = 10, strength = 16 } },
            { kind = 'state', on = 'target', trigger = 'attack', delay = 0, duration = 3000, slow = 0.2 }
        }
    },
    -- Makes Enemies Visible Who Cannot Be Seen, Which Lasts Longer Than The Sight Of The Place
    Item_DustOfRevelation = {
        use = 'self', targets = 'enemy_units', levels = 1,
        cooldown = 30000, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'sight', on = 'area', around = 'self', radius = 1000, delay = 0, duration = 2000 },
            { kind = 'state', on = 'area', around = 'self', radius = 1000, delay = 0, duration = 10000, weakens = { revealed = true } }
        }
    },
    -- An Area For Allies In Which The Hero Gets More Than The Others, If It Is In There
    Ability_Valkyrie3 = {
        use = 'self', targets = 'ally_units', levels = 4,
        cooldown = { 25000, 22000, 19000, 16000 }, manaCost = { 40, 35, 30, 20 }, range = { 600, 700, 800, 900 }, castTime = 1000, castActionTime = 0,
        effects = {
            { kind = 'disjoint', on = 'self', delay = 0 },
            { kind = 'move', on = 'self', speed = 1200, delay = 0 },
            { kind = 'state', on = 'self', delay = 0, duration = 0, disables = { stunned = true }, unknown = { duration = { removal = false } } },
            { kind = 'state', on = 'self', condition = 'self', speed = 1200, delay = 0, duration = 10000, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = { 0.05, 0.1, 0.15, 0.2 } } },
            { kind = 'state', on = 'allies', around = 'target', radius = 800, condition = 'not (self)', speed = 1200, delay = 0, duration = 5000, strengthens = { attackspeed = { 0.1, 0.2, 0.3, 0.4 }, movespeedmultiplier = { 0.05, 0.1, 0.15, 0.2 } } }
        }
    },
    -- An Area Without A Border That Can Be Seen: Whoever Gets Away From Where It Began Is Held For A Moment By A Second One Around The First, For Which It Has To Be The Same Unit
    Ability_DiseasedRider2 = {
        use = 'position', targets = 'enemy_units', levels = 4,
        cooldown = { 24000, 20000, 16000, 12000 }, manaCost = { 85, 90, 95, 100 }, range = 900, castTime = 300, castActionTime = 300,
        effects = {
            { kind = 'damage', on = 'area', around = 'target', radius = 250, delay = 650, amount = { 40, 60, 80, 100 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'target', radius = 250, delay = 650, duration = 4000, weakens = { magicarmor = { -1, -2, -3, -4 } }, unknown = { duration = { removal = false } } },
            { kind = 'push', on = 'area', around = 'target', radius = 250, condition = 'not (hasmodifier PlagueRider_W_PushImmunity)', delay = 650, duration = 4000, amount = -120, unknown = { duration = { removal = false } } },
            { kind = 'push', on = 'area', around = 'target', radius = 250, condition = 'hasmodifier PlagueRider_W_ImmobilePush', delay = 650, duration = 4000, amount = -2000, unknown = { duration = { removal = false } } },
            { kind = 'state', on = 'area', around = 'target', radius = 700, areaDuration = 4000, condition = 'hasstate state_diseasedrider_ability2_effect and self', delay = 650, duration = 500, disables = { immobilised = true }, unknown = { duration = { removal = false } } }
        }
    },
    -- An Aura Around Everybody, Which Brings Mana As Soon As One Of Them Is Killed By A Friend Of The Hero; Without The Modifier, Which It Has While It Is Switched On, It Only Collects Charges
    Ability_HellDemon3 = {
        with = 'soulreaper_ability3_Toggled', use = 'unit', targets = 'ally_heroes', levels = 4,
        cooldown = 0, manaCost = 0, range = 600, castTime = 500, castActionTime = 0,
        effects = {
            { kind = 'mana', on = 'target', delay = 0, amount = 0, unknown = { amount = { charges = { 10, 20, 30, 40 } } } },
            { kind = 'mana', on = 'self', condition = 'charges gt 0', delay = 0, amount = 0, unknown = { amount = { charges = { 10, 20, 30, 40 } } } },
            { kind = 'mana', on = 'self', trigger = 'death', condition = 'ally_objects_deadalive', delay = 0, amount = { 10, 20, 30, 40 } }
        }
    },
    -- Five Areas In A Row, Of Which Each After The First Does Less To Whoever Has Been In One Before; Each Slows A Little More
    Ability_Midas1 = {
        use = 'position', levels = 4,
        cooldown = 16000, manaCost = { 115, 130, 145, 160 }, range = 1000, castTime = 200, castActionTime = 200,
        effects = {
            { kind = 'damage', on = 'line', around = 'self', length = 200, radius = 175, delay = 250, amount = { 100, 140, 180, 220 }, type = 'Magic' },
            { kind = 'damage', on = 'line', around = 'self', length = 400, radius = 175, delay = 500, amount = { 100, 140, 180, 220 }, isAgain = true, type = 'Magic' },
            { kind = 'damage', on = 'line', around = 'self', length = 600, radius = 175, delay = 750, amount = { 100, 140, 180, 220 }, isAgain = true, type = 'Magic' },
            { kind = 'damage', on = 'line', around = 'self', length = 800, radius = 175, delay = 1000, amount = { 100, 140, 180, 220 }, isAgain = true, type = 'Magic' },
            { kind = 'damage', on = 'line', around = 'self', length = 1000, radius = 175, delay = 1250, amount = { 100, 140, 180, 220 }, isAgain = true, type = 'Magic' },
            { kind = 'state', on = 'line', around = 'self', length = 200, radius = 175, delay = 250, duration = 4000, slow = 0, unknown = { slow = { charges = 0.1 } } },
            { kind = 'state', on = 'line', around = 'self', length = 400, radius = 175, delay = 500, duration = 4000, slow = 0, unknown = { slow = { charges = 0.1 } } },
            { kind = 'state', on = 'line', around = 'self', length = 600, radius = 175, delay = 750, duration = 4000, slow = 0, unknown = { slow = { charges = 0.1 } } },
            { kind = 'state', on = 'line', around = 'self', length = 800, radius = 175, delay = 1000, duration = 4000, slow = 0, unknown = { slow = { charges = 0.1 } } },
            { kind = 'state', on = 'line', around = 'self', length = 1000, radius = 175, delay = 1250, duration = 4000, slow = 0, unknown = { slow = { charges = 0.1 } } }
        }
    },
    -- An Area That Hits The Closest Enemy Again And Again, And All Others A Little, So Nobody Is Hit By Both At Once
    Ability_Goldenveil1 = {
        use = 'self', targets = 'visible_enemy_units', levels = 4,
        cooldown = { 9000, 8000, 7000, 6000 }, manaCost = { 80, 100, 120, 140 }, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = 300, targetCount = 1, delay = 0, duration = 2750, hits = 12, amount = { 180, 300, 420, 540 }, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'self', radius = 325, condition = 'is not ent0', delay = 0, duration = 2750, hits = 12, amount = { 42, 60, 78, 96 }, type = 'Magic' }
        }
    },
    -- Flies Until It Meets An Enemy Or An Ally, With Whom The Hero Flies On; Whatever Happens Then Is Told For Both, But Only One Of Them Comes
    Ability_Mumra4_Ally = {
        use = 'position', targets = 'nonneutral_enemy_units_and_other_ally_heroes', levels = 3,
        cooldown = 20000, manaCost = 150, range = { 2000, 2500, 3000 }, castTime = 100, castActionTime = 100,
        effects = {
            { kind = 'state', on = 'line', around = 'self', radius = 125, length = { 2000, 2500, 3000 }, targetCount = 1, side = 'enemy', speed = { 4000, 5000, 6000 }, delay = 0, duration = 500, disables = { stunned = true } },
            { kind = 'damage', on = 'area', around = 'self', radius = 200, side = 'enemy', speed = { 4000, 5000, 6000 }, delay = 0, amount = { 75, 175, 275 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'self', radius = 200, side = 'enemy', speed = { 4000, 5000, 6000 }, delay = 0, duration = { 1000, 1500, 2000 }, disables = { stunned = true } },
            { kind = 'move', on = 'self', side = 'enemy', speed = { 4000, 5000, 6000 }, delay = 0 },
            { kind = 'state', on = 'self', side = 'enemy', speed = { 4000, 5000, 6000 }, delay = 0, duration = 0, disables = { stunned = true, silenced = true, disarmed = true, perplexed = true, immobilised = true }, strengthens = { invulnerable = true }, unknown = { duration = { removal = false } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 200, side = 'ally', speed = { 4000, 5000, 6000 }, delay = 0, amount = { 75, 175, 275 }, type = 'Magic' },
            { kind = 'state', on = 'area', around = 'self', radius = 200, side = 'ally', speed = { 4000, 5000, 6000 }, delay = 0, duration = { 1000, 1500, 2000 }, disables = { stunned = true } },
            { kind = 'move', on = 'self', side = 'ally', speed = { 4000, 5000, 6000 }, delay = 0 },
            { kind = 'state', on = 'self', side = 'ally', speed = { 4000, 5000, 6000 }, delay = 0, duration = 0, disables = { stunned = true, silenced = true, disarmed = true, perplexed = true, immobilised = true }, strengthens = { invulnerable = true }, unknown = { duration = { removal = false } } }
        }
    },
    -- Takes Less Damage From Behind, And Sends Out The Spikes Of Another Ability When It Has Taken Enough, Which Hurt More For Each Time That They Have Hit Before
    Ability_Armadon3 = {
        use = 'passive', levels = 4,
        effects = {
            { kind = 'state', on = 'self', trigger = 'always', condition = 'back_impact_angle le 100 and back_impact_angle + 0.55127 gt 0', delay = 0, strengthens = { incomingdamagemultiplier = { -0.179492, -0.269238, -0.358984, -0.44873 } }, unknown = { incomingdamagemultiplier = { back_impact_angle = false } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 650, trigger = 'damaged', condition = 'accumulator ge 130 and ability_level gt 0', speed = 2700, delay = 0, amount = { 20, 40, 60, 80 }, type = 'Physical', unknown = { level = { ability_level = false } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 650, trigger = 'damaged', condition = 'accumulator ge 130 and ability_level gt 0', speed = 2700, delay = 0, amount = { 20, 40, 60, 80 }, type = 'Physical', unknown = { amount = { charges = 25 }, level = { ability_level = false } } }
        }
    },
    -- Hurts Somebody Who Was Hit Shortly Before More, For Which There Is No Effect
    Ability_Armadon2 = {
        use = 'self', targets = 'enemy_units', levels = 4, unread = { 'onrefresh', 'useability' },
        cooldown = 3000, manaCost = 30, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = 650, speed = 2700, delay = 0, amount = { 20, 40, 60, 80 }, type = 'Physical' }
        }
    },
    -- Three Orbs Around The Hero, Each Of Which Hurts Somebody A Little Less Who Was Hit By Another One Before
    Ability_Calamity2 = {
        use = 'self', targets = 'enemy_units', levels = 4, unread = { 'dynamicrange', 'kill' },
        cooldown = 3000, manaCost = { 45, 50, 55, 60 }, range = 250, castTime = 500, castActionTime = 0,
        effects = {
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', delay = 0, amount = { 25, 50, 70, 95 }, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', delay = 0, amount = { 25, 50, 70, 95 }, isAgain = true, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', delay = 0, amount = { 25, 50, 70, 95 }, isAgain = true, type = 'Magic' },
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', condition = 'stack_entity != this_proxy_entity', delay = 0, amount = { 25, 50, 70, 95 }, type = 'Magic', unknown = { amount = { charges = { -2.5, -5, -7, -9.5 } } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', condition = 'stack_entity != this_proxy_entity', delay = 0, amount = { 25, 50, 70, 95 }, type = 'Magic', unknown = { amount = { charges = { -2.5, -5, -7, -9.5 } } } },
            { kind = 'damage', on = 'area', around = 'self', radius = 70, trigger = 'always', condition = 'stack_entity != this_proxy_entity', delay = 0, amount = { 25, 50, 70, 95 }, type = 'Magic', unknown = { amount = { charges = { -2.5, -5, -7, -9.5 } } } }
        }
    },
    -- Slows Less And Less, But Is Over With That Long Before The State Ends
    Ability_BabaYaga1 = {
        use = 'unit', targets = 'enemy_units', levels = 4, unread = { 'movespeedslowduration' },
        cooldown = { 15000, 12000, 9000, 6000 }, manaCost = { 80, 100, 120, 140 }, range = 500, castTime = 800, castActionTime = 450,
        effects = {
            { kind = 'damage', on = 'target', speed = 1000, delay = 0, amount = { 50, 75, 100, 125 }, type = 'Magic' },
            { kind = 'state', on = 'target', speed = 1000, delay = 0, duration = 15000, slow = { 0.2, 0.3, 0.4, 0.5 }, slowAtEnd = 0 },
            { kind = 'damage', on = 'target', speed = 1000, delay = 3000, duration = 12000, hits = 5, amount = { 75, 125, 200, 250 }, type = 'Magic' }
        }
    },
    -- Cannot Be Used For A Short Time After Damage
    Item_PortalKey = {
        use = 'position', levels = 1, unread = { 'startcooldown' },
        cooldown = 15000, manaCost = 75, range = 1100, castTime = 0, castActionTime = 0,
        effects = {
            { kind = 'move', on = 'self', delay = 0 },
            { kind = 'disjoint', on = 'self', delay = 0 }
        }
    },
    -- Multiplies The Damage Of Some Attacks
    Item_Critical2 = {
        use = 'passive', levels = 1,
        effects = {
            { kind = 'state', on = 'self', trigger = 'always', delay = 0, strengthens = { damage = 75, criticalchance = 0.2, criticalmultiplier = 2.4 } }
        }
    }
}

-- Returns A Value As A Text That Is The Same For The Same Content, Where A List Of Equal Numbers Is Written As One Of Them
local function Describe(value)
    if type(value) == 'number' then
        return ('%.5g'):format(value)
    elseif type(value) ~= 'table' then
        return tostring(value)
    end

    local parts = {}

    for name, content in pairs(value) do
        table.insert(parts, (type(name) == 'number' and '' or name .. '=') .. Describe(content))
    end

    if #value == 0 then
        table.sort(parts)
    end

    for index = 2, #value do
        if parts[index] ~= parts[1] then
            return '{' .. table.concat(parts, ' ') .. '}'
        end
    end

    return #value > 0 and parts[1] or '{' .. table.concat(parts, ' ') .. '}'
end

-- Puts Into The List Whatever One Reading Has And The Other Has Not
local function Compare(typeName, reading, expected, differences)
    local unread = {}

    -- Their Order Means Nothing Either
    for index, name in ipairs(reading.unread) do
        unread[index] = name
    end

    table.sort(unread)

    for _, field in ipairs({ 'use', 'targets', 'levels', 'cooldown', 'manaCost', 'range', 'castTime', 'castActionTime', 'channelTime', 'unread' }) do
        local actualText = Describe(field == 'unread' and unread or reading[field])
        local expectedText = Describe(expected[field] or field == 'unread' and {} or nil)

        if actualText ~= expectedText then
            table.insert(differences, ('%s: %s is %s instead of %s'):format(typeName, field, actualText, expectedText))
        end
    end

    local counts = {}

    for _, effect in ipairs(expected.effects) do
        local text = Describe(effect)

        counts[text] = (counts[text] or 0) + 1
    end

    for _, effect in ipairs(reading.effects) do
        local told = {}

        -- The Names Of States Are Compared With Those That Really Come In A Match
        for name, value in pairs(effect) do
            told[name] = name ~= 'state' and value or nil
        end

        local text = Describe(told)

        counts[text] = (counts[text] or 0) - 1
    end

    for text, count in pairs(counts) do
        if count ~= 0 then
            table.insert(differences, ('%s: %s %s'):format(typeName, count > 0 and 'misses' or 'has too much', text))
        end
    end
end

function checks.Known_Abilities_Are_Read_Right()
    local differences = {}

    for typeName, expected in pairs(knownAbilities) do
        local reading = object.knowledge.Read(typeName, expected.with and { [expected.with] = true })

        if reading then
            Compare(typeName, reading, expected, differences)
        else
            table.insert(differences, typeName .. ': could not be read')
        end
    end

    table.sort(differences)

    for _, difference in ipairs(differences) do
        Echo('Knowledge: ' .. difference)
    end

    if #differences > 0 then
        error(#differences .. ' differences, of which the first is: ' .. differences[1])
    end
end

-----------------------------------------------------------------------------
-- Every Ability And Every Item
-----------------------------------------------------------------------------

-- Nothing In A Match Lists All Heroes And All Items, So Their Names Are Here, Each Without What Its Row Begins With
local heroNames = { Hero_ = [[
    Accursed Adrenaline Aluna Andromeda Apex Arachna Armadon Artesia Artillery BabaYaga Behemoth Bephelgor Berzerker Blitz Bombardier Bubbles Bushwack
    Calamity Chi Chipper Chronos Circe CorruptedDisciple Cthulhuphant Dampeer Deadlift Deadwood Defiler Devourer DiseasedRider DoctorRepulsor Dreadknight
    DrunkenMaster DwarfMagi Ebulus Electrician Ellonia EmeraldWarden Empath Engineer Fade Fairy FlameDragon FlintBeastwood Flux ForsakenArcher Frosty
    Gauntlet Gemini Geomancer Gladiator Goldenveil Grinex Gunblade Hammerstorm Hantumon HellDemon Hellbringer Hiro Hunter Hydromancer Ichor Javaras
    Jereziah Kane Kenisis KingKlout Klanx Kraken Krixi Kunas Legionnaire Lodestone Magmar Maliken Martyr MasterOfArms Midas Mimix Moira Monarch MonkeyKing
    Moraxus Mumra Nitro Nomad Oogie Ophelia Panda Parallax Parasite Pearl Pestilence Plant PollywogPriest Predator Prisoner Prophet PuppetMaster
    Pyromancer Ra Rally Rampage Ravenor Revenant Rhapsody Riftmage Riptide Rocky Salomon SandWraith Sapphire Scar Scout ShadowBlade Shaman Shellshock
    Silhouette SirBenzington Skrap Solstice Soulstealer Succubis Taint Tarot Tempest Treant Tremble Tundra Valkyrie Vanya Vindicator Voodoo Warchief
    WitchSlayer WolfMan Xalynx Yogi Zephyr
]], [''] = 'wl_Warlock' }
local itemNames = { Item_ = [[
    AcolytesStaff AdevesCloak AlacrityBand ApprenticesRobe ArcaneBomb ArcaneBoots ArmorOfTheMadMage Astrolabe AxeOfTheMalphai BarrierIdol Beastheart
    BehemothsHeart BlessedArmband BloodChalice BloodRuby BloodborneMaul Bottle BoundEye BrainOfMaliken Broadsword Brutalizer Cheese Confluence
    CorruptedSword Critical1 Critical2 CrushingClaws DaemonicBreastplate Damage10 Damage9 Dawnbringer Dreamcatcher DuckBoots DustOfRevelation
    ElderParasite ElementUsersTome Energizer EnhancedMarchers EtherJewel Evasion Excruciator FauxBow FlamingEye Fleetfeet FlyingCourier FortunasDice
    Freeze FrostfieldPlate Frozenlight Gloves3 GlovesOfHaste Glowstone GoldenApple GraveLocket GrimoireOfPower GuardianRing Halberd HarkonsBlade
    HealthMana2 HealthPotion HelmOfTheVictim HomecomingStone HungrySpirit Hypercrown Immunity Insanitarius Intelligence5 Intelligence6 Intelligence7
    IoynStone IronBuckler IronShield JadeSpire LexTalionis LifeSteal4 LifeSteal5 Lifetube Lightbrand Lightning1 Lightning2 LoggersHatchet LuminousPrism
    LunarTear Madfreds_BrassKnuckles MagicArmor2 MajorTotem ManaBattery ManaBurn1 ManaBurn2 ManaEye ManaPotion ManaRegen3 Manatube Marchers
    MarkOfTheNovice MastersLegacy MightyBlade MinorTotem Morph MysticPotpourri MysticVestments NeophytesBook NihilCrystal NomesWisdom Nuke OpheliasPact
    PegasusBoots PerpetualCogwheel Pierce PlatedGreaves Platemail PortalKey PostHaste PowerSupply PretendersCrown Protect Punchdagger PushStaff Quickblade
    Regen RejuvenationPotion Replenish RestorationStone Revive Ringmail RunesOfTheBlight SacrificialStone SandScepter Sasuke Scarab Searinglight Shield2
    ShieldOfTheFive Sicarius Silence SnakeBracelet SolsBulwark SomazsSynchronizer Soulscream Soultrap SpellShards Spell_Sunder SpikedBola Splash Spyglass
    Stealth Steamboots Steamstaff Strength5 Strength6 StrengthAgility Striders Summon SwordOfTheHigh TokenOfSight TokenOfStealth ToxinClaws
    TrinketOfRestoration TwinBlades UltorsHeavyPlate VeiledRot VoidTalisman Voltstone Voulge Warhammer Warpcleft Weapon1 Weapon3 WhisperingHelm
    WindWhistle Wingbow
]], Reborn_Item_ = [[
    AcolytesStaff AlacrityBand ApprenticesRobe ArcaneBomb ArcaneBoots ArcaneNullifier ArmorOfTheMadMage Astrolabe AxeOfTheMalphai BarrierIdol Beastheart
    BehemothsHeart BlessedArmband BloodChalice BloodborneMaul Bottle BoundEye BrainOfMaliken Broadsword Brutalizer Confluence CorruptedSword Critical1
    CrushingClaws DaemonicBreastplate Damage9 Dawnbringer Dreamcatcher DuckBoots DustOfRevelation ElderParasite ElementUsersTome Energizer
    EnhancedMarchers Evasion Excruciator FauxBow FlamingEye Fleetfeet Freeze FrostfieldPlate Frozenlight Gloves3 GlovesOfHaste Glowstone GraveLocket
    GrimoireOfPower GuardianRing Halberd HarkonsBlade HealthMana2 HealthPotion HelmOfTheVictim HomecomingStone HungrySpirit Hypercrown Immunity
    Insanitarius Intelligence5 Intelligence6 Intelligence7 IronBuckler IronShield JadeSpire LexTalionis LifeSteal4 LifeSteal5 Lifetube Lightbrand
    Lightning1 LoggersHatchet LuminousPrism Madfreds_BrassKnuckles MagicArmor2 MajorTotem ManaBurn1 ManaBurn2 ManaEye ManaPotion ManaRegen3 Manatube
    Marchers MarkOfTheNovice MastersLegacy MidnightMorningStar MightyBlade MinorTotem Morph MysticPotpourri MysticVestments NeophytesBook NomesWisdom Nuke
    OpheliasPact Pierce PlatedGreaves Platemail PortalKey PostHaste PowerSupply PretendersCrown Protect Punchdagger PushStaff Quickblade RallysEdict Regen
    RejuvenationPotion Replenish Ringmail RunesOfTheBlight SandScepter Sasuke Scarab Searinglight Shield2 Sicarius Silence SomazsSynchronizer Soulscream
    Soultrap SpectralOwl SpellShards Spell_Sunder Splash Spyglass StaffOfTheGoddess Stealth Steamboots Steamstaff Strength5 Strength6 StrengthAgility
    Striders Summon TrinketOfRestoration TwinBlades UltorsHeavyPlate VeiledRot VoidTalisman Voulge Warhammer Warpcleft Weapon1 Weapon3 WhisperingHelm
    WindWhistle Wingbow
]] }

-- The Places Of A Hero's Definition That Hold Its Own Abilities
local lastAbilityPlace = 8

local kinds = { damage = true, heal = true, mana = true, state = true, dispel = true, disjoint = true, block = true, interrupt = true, push = true, move = true, summon = true, sight = true }
local receivers = { target = true, area = true, line = true, self = true, allies = true }

-- Returns The Names With What Their Row Begins With, In An Order That Is The Same In Every Match
local function ListNames(rows)
    local names = {}

    for beginning, row in pairs(rows) do
        for name in row:gmatch('%S+') do
            table.insert(names, beginning .. name)
        end
    end

    table.sort(names)

    return names
end

local function ListAbilities()
    local names = {}
    local isListed = {}

    for _, heroName in ipairs(ListNames(heroNames)) do
        local hero = HoN.GetDefinition(heroName)

        for place = 0, lastAbilityPlace do
            local name = hero.attributes['inventory' .. place] or ''

            if name ~= '' and not isListed[name] then
                isListed[name] = true

                -- One Hero Names An Ability That Does Not Exist
                if HoN.GetDefinition(name) ~= nil then
                    table.insert(names, name)
                end
            end
        end
    end

    return names
end

-- Returns What Is Wrong With The Form Of A List Of Numbers, Which Everybody Relies On Who Uses It
local function FindMistakeInList(list, levels)
    if type(list) ~= 'table' or #list ~= levels then
        return 'does not have one value for each level'
    end

    for _, number in ipairs(list) do
        if type(number) ~= 'number' or number ~= number then
            return 'holds something that is no number'
        end
    end
end

local function FindMistakeInEffect(effect, levels)
    if not kinds[effect.kind] or not receivers[effect.on] then
        return 'has the kind ' .. tostring(effect.kind) .. ' on ' .. tostring(effect.on)
    elseif effect.delay == nil then
        return 'has no delay'
    elseif (effect.on == 'area' or effect.on == 'line') and effect.radius == nil then
        return 'has no radius'
    elseif (effect.kind == 'damage' or effect.kind == 'heal' or effect.kind == 'mana') and effect.amount == nil then
        return 'has no amount'
    elseif effect.kind == 'damage' and effect.type == nil then
        return 'has no type'
    elseif effect.kind == 'state' and not (effect.disables or effect.slow or effect.strengthens or effect.weakens) then
        return 'is a state that does nothing'
    end

    for _, field in ipairs({ 'delay', 'within', 'speed', 'radius', 'radiusAtStart', 'length', 'areaDuration', 'targetCount', 'amount', 'duration', 'hits', 'slow', 'slowAtEnd', 'count', 'chance' }) do
        local mistake = effect[field] ~= nil and FindMistakeInList(effect[field], levels)

        if mistake then
            return 'has a ' .. field .. ' that ' .. mistake
        end
    end
end

-- Returns Whether A Fight Has Something From An Effect That Comes From The Use, At Once Or After It; Seeing Somebody Alone, And What Only Hinders The Hero Itself, Do Not Count
local function IsUsefulInFight(effect, use)
    if effect.trigger ~= nil and effect.within == nil and not (use == 'toggle' and (effect.trigger == 'attack' or effect.trigger == 'always')) then
        return false
    elseif effect.kind == 'sight' then
        return false
    elseif effect.kind == 'state' then
        for name in pairs(effect.on ~= 'self' and effect.weakens or {}) do
            if name ~= 'revealed' and name ~= 'sighted' then
                return true
            end
        end

        return effect.strengthens ~= nil or effect.on ~= 'self' and (effect.disables ~= nil or effect.slow ~= nil)
    end

    return true
end

-- What Only Holds In Other Kinds Of Matches, And What The Hero Needs A Certain Item For
local rareModifiers = { soccer = true, krosmode = true, rapidfire = true, team_deathmatch = true, ult_boost = true }

-- Returns Whether It Has A Useful Effect As Long As One Of These Modifiers Holds, Or Without One
local function IsUseful(name, modifier)
    local reading = object.knowledge.Read(name, modifier and { [modifier] = true })

    for _, effect in ipairs(reading.effects) do
        if IsUsefulInFight(effect, reading.use) then
            return true
        end
    end

    return false
end

-- Reads All Of Them, Prints How Many Of Those That Can Be Used Have A Useful Effect, And Returns The Share
local function ReadAll(what, names)
    local usable, useful, changing = 0, 0, 0
    local rest = {}

    for _, name in ipairs(names) do
        local reading = object.knowledge.Read(name)

        if not reading then
            error(name .. ' could not be read')
        end

        for _, effect in ipairs(reading.effects) do
            local mistake = FindMistakeInEffect(effect, reading.levels)

            if mistake then
                error(name .. ': an effect ' .. mistake .. ': ' .. Describe(effect))
            end
        end

        if reading.use ~= 'passive' then
            usable = usable + 1

            if IsUseful(name) then
                useful = useful + 1
            else
                local found = nil

                for modifier in pairs(reading.modifiers) do
                    if found == nil and not rareModifiers[modifier] and IsUseful(name, modifier) then
                        found = modifier
                    end
                end

                changing = changing + (found and 1 or 0)
                table.insert(rest, name .. (found and ', which has one with ' .. found or #reading.unread > 0 and ' (' .. table.concat(reading.unread, ', ') .. ')' or ''))
            end
        end
    end

    Echo(('Knowledge: %d of %d usable %s have an effect for a fight, and %d more with a modifier'):format(useful, usable, what, changing))

    for _, name in ipairs(rest) do
        Echo('Knowledge: without one: ' .. name)
    end

    return (useful + changing) / usable
end

function checks.Every_Ability_Is_Read_Without_An_Error()
    local share = ReadAll('abilities', ListAbilities())

    ReadAll('items', ListNames(itemNames))

    if share < 0.9 then
        error(('only %.1f%% of the usable abilities have an effect for a fight'):format(share * 100))
    end
end

function checks.Whole_Team_Reads_Each_Definition_Once()
    local GetDefinition = HoN.GetDefinition
    local brain = HoN.GetTeamBotBrain()
    local count, askingCount = 0, 0

    Replace(brain, 'readings', {})
    Replace(object.knowledge, 'Update', function() end)
    Replace(HoN, 'GetDefinition', function(typeName)
        count = count + 1

        return GetDefinition(typeName)
    end)

    Replace(HoN, 'GetTeamBotBrain', function()
        askingCount = askingCount + 1

        return brain
    end)

    local reading = brain.knowledge.Read('Ability_Frosty1')

    Expect('what the brain of the team reads first', reading.use, 'position')
    -- The Game Writes A Warning Each Time When It Does
    Expect('how often the brain of the team asked for itself', askingCount, 0)
    count = 0
    Expect('whether the bot gets the same table', object.knowledge.Read('Ability_Frosty1') == reading, true)
    Expect('how often a definition was asked for again', count, 0)
end

function checks.Definition_That_Raises_An_Error_Does_Not_Keep_The_Rest_From_Being_Read()
    local GetDefinition, Update = HoN.GetDefinition, object.knowledge.Update
    local hero = WaitFor('the hero', 30, function() return object:GetHeroUnit() end)
    local broken, last = hero:GetAbility(0):GetTypeName(), hero:GetAbility(3):GetTypeName()
    local errors = 0

    -- The Other Team Would Read The Broken Definition Too
    for _, team in ipairs({ HoN.GetLegionTeam(), HoN.GetHellbourneTeam() }) do
        for _, bot in ipairs(GetBots(team)) do
            Replace(bot.knowledge, 'Update', function() end)
        end
    end

    -- It Asks For Some Of The Abilities Earlier, And So For The Ability After The Broken One
    Replace(HoN.GetTeamBotBrain().income, 'Update', function() end)

    -- A Reading That Has Begun Already Can Be Past The Broken One
    Replace(object.knowledge.shared, 'readingAhead', nil)
    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(HoN, 'GetDefinition', function(typeName)
        local definition = GetDefinition(typeName)

        -- Something In It That No Definition Of The Game Has
        return typeName == broken and { name = definition.name, attributes = definition.attributes, children = { { name = 'onimpact', attributes = {}, children = { { name = 'damage', attributes = { amount = {} }, children = {} } } } } } or definition
    end)

    local reading = WaitFor('the ability after it', 30, function()
        errors = errors + (pcall(Update) and 0 or 1)

        local readings = HoN.GetTeamBotBrain().readings.knowledge

        return readings ~= nil and readings.abilities[last]
    end)

    Expect('how often there was an error', errors, 1)
    Expect('whether the ability after it has effects', #reading.effects > 0, true)
    Expect('what is known of the broken one', Describe(object.knowledge.Read(broken).unread), 'error')
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainFlintBeastwoodBot@5
function checks.Abilities_Are_Read_Ahead_Bit_By_Bit()
    local GetDefinition, Update = HoN.GetDefinition, object.knowledge.Update
    local count, most, isReadingAhead = 0, 0, false
    local names, others = {}, { 'Ability_Predator4', 'Ability_WitchSlayer2', 'Ability_Frosty4' }

    for _, team in ipairs({ HoN.GetLegionTeam(), HoN.GetHellbourneTeam() }) do
        for _, hero in pairs(HoN.GetHeroes(team)) do
            local attributes = GetDefinition(hero:GetTypeName()).attributes

            for slot = 0, 3 do
                table.insert(names, attributes['inventory' .. slot])
            end
        end

        -- The Other Team Reads On Its Own
        for _, bot in ipairs(team ~= object:GetTeam() and GetBots(team) or {}) do
            Replace(bot.knowledge, 'Update', function() end)
        end
    end

    Expect('whether there are abilities of both heroes to read', #names >= 8, true)
    Replace(HoN.GetTeamBotBrain(), 'readings', {})

    -- Other Modules Read Definitions Too
    Replace(object.knowledge, 'Update', function()
        isReadingAhead = true
        Update()
        isReadingAhead = false
    end)

    Replace(HoN, 'GetDefinition', function(typeName)
        count = count + (isReadingAhead and 1 or 0)

        return GetDefinition(typeName)
    end)

    local abilities = nil

    -- What Somebody Cannot Wait For Is Read In Between
    WaitFor('the abilities of all heroes', 60, function()
        local knowledge = HoN.GetTeamBotBrain().readings.knowledge

        most, count = math.max(most, count), 0
        abilities = knowledge ~= nil and knowledge.abilities or {}

        if next(abilities) ~= nil and #others > 0 then
            object.knowledge.Read(table.remove(others))
        end

        for _, name in ipairs(names) do
            if abilities[name] == nil then
                return false
            end
        end

        return #others == 0
    end)

    Expect('how many definitions were read in one frame at most', most, 1)

    local ahead = abilities

    Replace(HoN.GetTeamBotBrain(), 'readings', {})

    for name, reading in pairs(ahead) do
        -- Only There If Somebody Has Asked For The Effects At A Level In The Meantime, And Not At All In A Reading Of What Has No Definition
        if reading then
            reading.effectsAtLevel = nil
        end

        if not name:find(' with ', 1, true) then
            Expect('what ' .. name .. ' does', Describe(object.knowledge.Read(name)), Describe(reading))
        end
    end
end

-----------------------------------------------------------------------------
-- What Really Happens In A Match
-----------------------------------------------------------------------------

-- The Heroes Who Use Their Abilities In Each Match, By The Hero That The Bot Of The Checks Has In It
local usersByHero = {
    Hero_Frosty = 'Hero_Frosty Hero_Kunas Hero_Pyromancer Hero_Ebulus',
    Hero_FlintBeastwood = 'Hero_FlintBeastwood Hero_Valkyrie Hero_Hammerstorm Hero_Andromeda',
    Hero_Magmar = 'Hero_Magmar Hero_Rocky Hero_Tempest Hero_Kraken',
    Hero_Predator = 'Hero_Predator Hero_Armadon Hero_Tundra Hero_Hantumon',
    Hero_WitchSlayer = 'Hero_WitchSlayer Hero_Voodoo Hero_Devourer Hero_Jereziah'
}

-- The Items That The Last Of Them Tries, Of Which The First One Only Has An Effect With An Attack
local itemsByHero = {
    Hero_Frosty = 'Item_Pierce Item_Nuke Item_FrostfieldPlate Item_Morph',
    Hero_FlintBeastwood = 'Item_Strength6 Item_SpikedBola Item_Immunity Item_ArcaneBomb',
    Hero_Magmar = 'Item_Dawnbringer Item_Cheese Item_EnhancedMarchers Item_ElderParasite',
    Hero_Predator = 'Item_ToxinClaws Item_VoidTalisman Item_GoldenApple Item_ArcaneBoots',
    Hero_WitchSlayer = 'Item_Frozenlight Item_ArmorOfTheMadMage Item_UltorsHeavyPlate Item_SandScepter'
}

-- What Nobody Can See Used Here: One Throws A Unit That Stands Beside The Hero, One Is For Creeps Alone, And Two Have Neither A Cost Nor A Cooldown
local unusedAbilities = { Ability_Rocky2 = true, Ability_Tempest2 = true, Ability_Tundra3_Sub = true, Ability_Hantumon4 = true }

-- What Hero Levels These Checks Work With: The Users Have Learned Neither The First Nor The Last Level Of An Ability, And The Others Survive Every One
local userLevel, targetLevel = 11, 25

-- Even Ground Away From The Lanes And From The Camps Of The Jungle; What One Ability Leaves Behind Does Not Reach The Next One, Which Is Used At The Other Place
local places = { Vector3.Create(11100, 6200), Vector3.Create(12100, 6200) }

-- Whatever An Ability Has Left Behind Is Within This Distance Of The First Place
local widestUse = 3000

-- What "HoN.GetUnitsInRadius" Is Asked For
local heroes, alive = 0x04, 0x20

-- An Effect May Differ By A Tenth, And Its Time By Two Steps Of The Match Server Where That Is More
local closeShare = 0.1
local timeTolerance = 2 * HoN.GetFrameLength()

-- How Long The Effects Of One Use Are Watched At Most, In Milliseconds
local longestWatch = 15000

-- The Match Server Gives No Unit Of Such A Short Match A Higher Number Than This
local highestEntityID = 4000

-- The Lowest Speed That Slows Can Leave To A Unit, In Game Units Per Second
local lowestSpeed = 100

-- How Far A Unit May Be Moved By Nothing But Its Neighbours, In Game Units
local jostling = 60

-- What A Bot Can Ask A Unit About The Things That Disable It
local disableCalls = { stunned = 'IsStunned', silenced = 'IsSilenced', disarmed = 'IsDisarmed', immobilised = 'IsImmobilized', perplexed = 'IsPerplexed' }

-- What Makes A State Matter To A Reader, As Its Definition Names It, With The Field In Which The Reader Puts It
local stateAttributes = {
    stunned = 'disables', silenced = 'disables', disarmed = 'disables', immobilized = 'disables', perplexed = 'disables', restrained = 'disables',
    movespeedslow = 'slow', movespeedslowstart = 'slow'
}

for name in ('invulnerable immunitytype stealthtype movespeed movespeedmultiplier attackspeed attackspeedslow armor magicarmor damage basedamagemultiplier healthregen'):gmatch('%S+') do
    stateAttributes[name] = 'strengthens'
end

local function IsClose(actual, expected, leastTolerance)
    return math.abs(actual - expected) <= math.max(math.abs(expected) * closeShare, leastTolerance or 0)
end

-- Returns The Number Of A Unit's Property That A Part Of An Amount Is Worked Out From, Or Nothing If A Bot Cannot Ask For It
local function GetProperty(name, watched)
    local owner, property = name:match('^(%a+)_(%a+)$')
    local calls = { health = 'GetHealth', maxhealth = 'GetMaxHealth', mana = 'GetMana', maxmana = 'GetMaxMana', strength = 'GetStrength', intelligence = 'GetIntelligence', agility = 'GetAgility', level = 'GetLevel' }
    local unit = owner == 'source' and watched.user.unit or owner == 'target' and watched.victim.unit or nil

    local call = calls[property]

    return unit ~= nil and call ~= nil and unit[call] ~= nil and unit[call](unit) or nil
end

-- Returns The Amount Of An Effect, Or Nothing If It Has A Part That Only The Match Decides
local function GetAmount(effect, watched)
    local amount = effect.amount

    if effect.isPerSecond then
        if effect.areaDuration == nil then
            return nil
        end

        amount = amount * effect.areaDuration / 1000
    elseif effect.areaDuration ~= nil and not effect.isOnce and (effect.duration or 0) > 0 and effect.hits == nil then
        -- As Long As The Hero Stays There, It Begins Again And Again
        amount = amount * (effect.areaDuration + effect.duration) / effect.duration
    end

    for name, factor in pairs(effect.unknown ~= nil and effect.unknown.amount or {}) do
        local property = GetProperty(name, watched)

        if property == nil or not factor then
            return nil
        end

        amount = amount + factor * property
    end

    return amount
end

-- Returns Whether An Effect Of The Use, Or Of The Attack, Meets One Of The Three Heroes, Who All Stand Where The Areas Reach
local function Meets(effect, who, watched)
    if effect.trigger ~= watched.trigger or effect.side == 'enemy' and watched.targetName ~= 'victim' or effect.side == 'ally' and watched.targetName == 'victim' then
        return false
    elseif effect.isForOthers and (watched[who] == watched.target or effect.around == 'self' and who == 'user') then
        return false
    elseif effect.on == 'target' then
        return watched[who] == watched.target
    elseif effect.on == 'self' then
        return who == 'user'
    elseif effect.on == 'allies' then
        return who == 'user' or who == 'ally'
    end

    return who == 'victim' or who == 'ally' and effect.isForAll == true
end

-- Returns How Long Something Flies, Or An Area Grows, To Get That Far, In Milliseconds
local function GetFlight(effect, distance)
    if effect.isOnce and effect.radiusAtStart ~= nil then
        return effect.areaDuration * math.max(0, distance - effect.radiusAtStart) / (effect.radius - effect.radiusAtStart)
    end

    local speed = effect.speed or 0

    return speed > 0 and math.max(0, distance - (effect.impactDistance or 0)) / speed * 1000 or 0
end

-- Returns The Effects Of A Kind That Meet A Hero, With The Time From The Use At Which They Begin And End, And Whether All Of This Is Known
local function Predict(kind, who, watched)
    local expected = {}

    for _, effect in ipairs(watched.effects) do
        if effect.kind == kind and Meets(effect, who, watched) then
            local unknown = effect.unknown or {}
            -- A Line Meets A Unit As Soon As It Is Within The Radius
            local distance = effect.length ~= nil and math.max(0, (effect.around == 'self' and watched.distance or 0) - effect.radius) or effect.around == 'target' and watched.reach or watched.distance
            local start = effect.delay + GetFlight(effect, distance)
            local span = not effect.isOnce and effect.areaDuration or 0

            table.insert(expected, {
                effect = effect, start = start, finish = effect.isPerSecond and effect.areaDuration == nil and math.huge or start + span + (effect.duration or 0) + (effect.interval ~= nil and (effect.hits - 1) * effect.interval or 0),
                period = effect.interval ~= nil and effect.interval > effect.duration and effect.interval or nil,
                isCertain = effect.condition == nil and effect.chance == nil and unknown.delay == nil and unknown.duration == nil and unknown.areaDuration == nil
            })
        end
    end

    return expected
end

-- Returns The Smallest Of The Distances That All Effects Reach, With Some Room
local function ChooseDistance(ability, use, effects)
    local distance = 500

    if use ~= 'self' and use ~= 'toggle' and ability:GetRange() > 0 then
        distance = math.min(distance, ability:GetRange() * 0.8)
    end

    for _, effect in ipairs(effects) do
        if effect.trigger == nil and effect.around == 'self' then
            distance = math.min(distance, (effect.length or effect.on ~= 'line' and (effect.radiusAtStart or effect.radius) or distance) * 0.7)
        end
    end

    return math.max(distance, ability:GetMinRange(), 130)
end

-- Has The Hero Use The Ability As Its Use Says
local function UseAbility(user, ability, use, target)
    local position = target:GetPosition()
    local order = ability:GetTypeName():find('^Item_') and 'OrderItem' or 'OrderAbility'

    if use == 'unit' then
        object[order .. 'Entity'](object, ability, target)
    elseif use == 'position' then
        object[order .. 'Position'](object, ability, position)
    elseif use == 'line' then
        object[order .. 'Vector'](object, ability, position, position + Vector3.Create(100, 0))
    elseif use == 'unitAndLine' then
        object[order .. 'EntityVector'](object, ability, target, Vector3.Create(200, 0))
    else
        object[order](object, ability)
    end

    -- Otherwise, It Would Attack The Enemy Afterwards
    object:Order(user, 'Hold', 'back')
end

local function StartWatching(unit)
    WaitFor('"' .. tostring(unit:GetTypeName()) .. '" to be ready', 5, function() return unit:IsAlive() and unit:GetMoveSpeed() ~= nil and unit:GetMana() ~= nil end)

    return { unit = unit, position = unit:GetPosition(), speed = unit:GetMoveSpeed(), slow = 0, health = unit:GetHealth(), healed = 0, lostMana = 0, gainedMana = 0, mana = unit:GetMana(), firstMana = unit:GetMana(), times = {}, firstTimes = {}, events = {} }
end

-- Notes What Happens To The User, Of Which No Bot Gets Any Events
local function WatchUser(watched)
    local user = watched.user
    local unit = user.unit
    local health, mana = unit:GetHealth(), unit:GetMana()
    local step = HoN.GetFrameLength() / 1000

    -- It Cannot Get More Than It Lacks
    user.lackingHealth = math.max(user.lackingHealth or 0, unit:GetMaxHealth() - health)
    user.lackingMana = math.max(user.lackingMana or 0, unit:GetMaxMana() - mana)
    -- What Comes Back By Itself Comes In Each Step
    user.healed = user.healed + math.max(0, health - user.health - unit:GetHealthRegen() * step)
    user.gainedMana = user.gainedMana + math.max(0, mana - user.mana - unit:GetManaRegen() * step)
    user.health = health

    for _, state in ipairs(Testing.GetStates(watched.userID)) do
        if state.exists and not user.states[state.index] then
            user.states[state.index] = true
            table.insert(user.events, { Type = 'State', StateName = state.name, StateDuration = state.lifetime, TimeStamp = HoN.GetGameTime() })
        end
    end
end

-- Notes What A Bot Can See Of A Hero In This Step
local function Watch(watched)
    local unit = watched.unit

    for disable, call in pairs(disableCalls) do
        if unit[call](unit) then
            watched.times[disable] = (watched.times[disable] or 0) + HoN.GetFrameLength()
            watched.firstTimes[disable] = watched.firstTimes[disable] or HoN.GetGameTime() - HoN.GetFrameLength()
        end
    end

    -- In Its First Step, A State Can Still Be Without The Modifier That It Gives Itself
    local slow = 1 - (unit:GetMoveSpeed() or watched.speed) / watched.speed

    watched.slow = math.max(watched.slow, math.min(slow, watched.formerSlow or 0))
    watched.formerSlow = slow

    local mana = unit:GetMana() or watched.mana

    -- What Comes Back By Itself Hides A Part Of What Is Taken, But Not While The Hero Has All Its Mana
    if mana < watched.mana then
        watched.lostMana = watched.lostMana + watched.mana - mana + (unit:GetManaRegen() or 0) * HoN.GetFrameLength() / 1000
    end

    watched.mana = mana
    watched.lastPosition = unit:GetPosition() or watched.lastPosition
    watched.magicResistance, watched.physicalResistance = unit:GetMagicResistance() or watched.magicResistance, unit:GetPhysicalResistance() or watched.physicalResistance
end

-- Adds A Comparison To The Results, Of Which The Ones That Failed Are Printed
local function Judge(results, ability, what, isRight, expected, actual)
    results.count = results.count + 1

    if not isRight then
        table.insert(results.differences, ('%s: %s: expected %s, got %s'):format(ability:GetTypeName(), what, Describe(expected), Describe(actual)))
    end
end

-- Compares All Damage That The Hero Has Taken
local function JudgeDamage(results, ability, watched)
    local expected = Predict('damage', 'victim', watched)
    local total, attempted, applied, withResistance = 0, 0, 0, 0
    local isCertain = true
    local types, actualTypes = {}, {}

    local isCounted = {}

    for _, item in ipairs(expected) do
        local amount = GetAmount(item.effect, watched)
        local state = item.effect.state

        isCertain = isCertain and item.isCertain and amount ~= nil and item.finish <= longestWatch
        types[item.effect.type] = true

        -- Whoever Is In A State Already Does Not Get Its Damage Again
        if not item.effect.isAgain or not isCounted[state] then
            total = total + (amount or 0)
        end

        isCounted[state or ''] = true
    end

    -- What Only Comes With An Attack Or The Like Can Have Come Too
    for _, effect in ipairs(watched.effects) do
        isCertain = isCertain and not (effect.kind == 'damage' and effect.on == 'target' and effect.trigger ~= watched.trigger)
    end

    local outside = 0

    for _, event in ipairs(watched.victim.events) do
        -- The Attacks Of What Was Summoned Say Nothing About The Ability Itself
        if event.Type == 'Damage' and event.DamageAttempted > 0 and event.DamageSuperType ~= 'Attack' then
            local time = event.TimeStamp - watched.time
            local isInside = false
            local isPhysical, isMagic = event.DamageType:find('Physical', 1, true) ~= nil, event.DamageType:find('Magic', 1, true) ~= nil

            for _, item in ipairs(expected) do
                local tolerance = math.max(timeTolerance, item.start * closeShare)

                isInside = isInside or not item.isCertain or time >= item.start - tolerance and time <= item.finish + tolerance
            end

            attempted = attempted + event.DamageAttempted
            applied = applied + event.DamageApplied
            outside = outside + (isInside and 0 or event.DamageAttempted)

            -- The Event Has No Name For A Type Against Which No Immunity Helps
            if event.DamageType == '' or event.DamageType == 'None' then
                isMagic = types.SuperiorMagic or false
                isPhysical = types.SuperiorPhysical or false
            end

            withResistance = withResistance + event.DamageAttempted * (1 - (isPhysical and event.physicalResistance or isMagic and event.magicResistance or 0))
            actualTypes[isMagic and types.SuperiorMagic and event.DamageType:find('Magic', 1, true) == nil and 'SuperiorMagic' or isMagic and (event.DamageType:find('SuperiorMagic', 1, true) and 'SuperiorMagic' or 'Magic') or isPhysical and (event.DamageType:find('SuperiorPhysical', 1, true) and 'SuperiorPhysical' or 'Physical') or 'None'] = true
        end
    end

    if #expected == 0 and attempted == 0 then
        return
    end

    if isCertain then
        Judge(results, ability, 'damage', IsClose(attempted, total, 1), total, attempted)
    elseif #expected > 0 then
        Echo(('Knowledge: %s: damage is not certain: known are %.0f, got %.0f'):format(ability:GetTypeName(), total, attempted))
    end

    if attempted > 0 and #expected > 0 then
        Judge(results, ability, 'type of the damage', Describe(actualTypes) == Describe(types) or not isCertain, types, actualTypes)
        Judge(results, ability, 'damage after the armour', IsClose(applied, withResistance, 1), withResistance, applied)
        Judge(results, ability, 'damage at another time', outside <= attempted * closeShare, 0, outside)
    end
end

local function HasVisibleDisable(effect)
    for disable in pairs(effect.disables or {}) do
        if disableCalls[disable] ~= nil then
            return true
        end
    end

    return false
end

-- Returns Whether An Effect On The Hero Has What This Attribute Of A State Does, Or Whether This State Is Told For Something That The Use Can Set Off
local function IsToldOf(name, field, stateName, who, watched)
    for _, effect in ipairs(watched.effects) do
        local isSetOff = effect.trigger ~= nil and (effect.trigger == watched.trigger or effect.within ~= nil)

        if isSetOff and effect.state ~= nil and effect.state:lower() == stateName:lower() then
            return true
        end
    end

    for _, item in ipairs(Predict('state', who, watched)) do
        local effect = item.effect

        if field == 'slow' and effect.slow ~= nil or field == 'disables' and (effect.disables or {})[name == 'immobilized' and 'immobilised' or name]
            or field == 'strengthens' and ((effect.strengthens or {})[name] or (effect.weakens or {})[name]) then
            return true
        end
    end

    return false
end

-- Compares The States That Have Come To A Hero, With Their Times
local function JudgeStates(results, ability, watched, who)
    local events = {}
    local isJudged = {}

    for _, event in ipairs(watched[who].events) do
        if event.Type == 'Debuff' or event.Type == 'Buff' or event.Type == 'State' then
            table.insert(events, event)
        end
    end

    for _, item in ipairs(Predict('state', who, watched)) do
        local effect = item.effect
        local duration = effect.duration or 0
        local best, bestDifference = nil, math.huge

        -- A State That Is Put On A Unit Again And Again Is Told Only Once, So Several Effects Can Be The Same Event
        for _, event in ipairs(events) do
            local difference = math.abs(event.TimeStamp - watched.time - item.start) + math.abs(event.StateDuration - duration)

            if difference < bestDifference and (effect.state == nil or effect.state:lower() == event.StateName:lower()) then
                best, bestDifference = event, difference
            end
        end

        -- Hidden States Have No Event, But A Bot Sees For How Long One Has Disabled The Hero
        if item.isCertain and item.start <= longestWatch and not HasVisibleDisable(effect) then
            local what = ('state on the %s that %s'):format(who, Describe({ effect.disables or false, effect.slow or false, effect.strengthens or false, effect.weakens or false }))

            if best == nil then
                Judge(results, ability, what, false, 'one', 'none')
            else
                Judge(results, ability, what .. ', duration of ' .. best.StateName, IsClose(best.StateDuration, duration, timeTolerance), duration, best.StateDuration)
                Judge(results, ability, what .. ', time of ' .. best.StateName, IsClose(best.TimeStamp - watched.time, item.start, timeTolerance), item.start, best.TimeStamp - watched.time)
            end
        end
    end

    for _, event in ipairs(events) do
        local attributes = HoN.GetDefinition(event.StateName).attributes
        local found = {}

        for name, field in pairs(stateAttributes) do
            local text = attributes[name] or ''

            if text ~= '' and text ~= '0' and text ~= 'false' and not IsToldOf(name, field, event.StateName, who, watched) then
                table.insert(found, name .. '=' .. text)
            end
        end

        if #found > 0 and not isJudged[event.StateName] then
            isJudged[event.StateName] = true
            Judge(results, ability, ('state on the %s that nobody expects, after %d'):format(who, event.TimeStamp - watched.time), false, 'none', event.StateName .. ' with ' .. table.concat(found, ' '))
        end
    end
end

-- Compares How Long Each Thing That A Bot Can See Has Disabled A Hero, And How Much It Was Slowed
local function JudgeDisables(results, ability, watched, who)
    local expected = Predict('state', who, watched)
    local slow, slows = 0, true

    for disable in pairs(disableCalls) do
        local isCertain, hasOne = true, false
        local time, start = 0, math.huge

        for _, item in ipairs(expected) do
            if (item.effect.disables or {})[disable] then
                isCertain = isCertain and item.isCertain
                hasOne = true
                start = math.min(start, item.start)
            end
        end

        for step = 0, watched.duration, HoN.GetFrameLength() do
            for _, item in ipairs(expected) do
                local isBetween = item.period ~= nil and (step - item.start) % item.period >= item.effect.duration

                if (item.effect.disables or {})[disable] and step >= item.start and step < item.finish and not isBetween then
                    time = time + HoN.GetFrameLength()

                    break
                end
            end
        end

        local actual = watched[who].times[disable] or 0

        if hasOne and isCertain or not hasOne and actual > 0 then
            Judge(results, ability, ('time for which the %s is %s'):format(who, disable), IsClose(actual, time, 2 * timeTolerance), time, actual)
        end

        if hasOne and isCertain and actual > 0 then
            local actualStart = watched[who].firstTimes[disable] - watched.time

            Judge(results, ability, ('time after which the %s is %s'):format(who, disable), IsClose(actualStart, start, timeTolerance), start, actualStart)
        end
    end

    for _, item in ipairs(expected) do
        local effect, unknown = item.effect, item.effect.unknown or {}
        local change = (effect.weakens or {}).movespeed

        if effect.slow ~= nil or change ~= nil then
            slow = math.max(slow, (effect.slowAtEnd or 0) > (effect.slow or 0) and effect.slowAtEnd or effect.slow or -change / watched[who].speed)
            slows = slows and item.isCertain and unknown.slow == nil and unknown.movespeed == nil
        end
    end

    if slows and (slow > 0 or watched[who].slow > 0.01) then
        -- No Unit Is Ever Slower Than This
        slow = math.min(slow, 1 - lowestSpeed / watched[who].speed)
        Judge(results, ability, 'slow of the ' .. who, IsClose(watched[who].slow, slow, 0.02), slow, watched[who].slow)
    end
end

local function JudgeHealing(results, ability, watched, who)
    local expected = Predict('heal', who, watched)
    local total, healed = 0, 0
    local isCertain = true

    for _, item in ipairs(expected) do
        local amount = GetAmount(item.effect, watched)

        isCertain = isCertain and item.isCertain and amount ~= nil and item.finish <= longestWatch
        total = total + (amount or 0)
    end

    for _, event in ipairs(watched[who].events) do
        if event.Type == 'Heal' or event.Type == 'Set_Health' then
            healed = healed + event.Healed
        end
    end

    if who == 'user' then
        total, healed = math.min(total, watched.user.lackingHealth), watched.user.healed
    end

    if isCertain and (total ~= 0 or healed > 5) then
        Judge(results, ability, 'healing of the ' .. who, IsClose(healed, total, who == 'user' and 5 or 1), total, healed)
    end
end

-- Compares The Mana That The User Gets
local function JudgeManaOfUser(results, ability, watched)
    local total = 0

    for _, item in ipairs(Predict('mana', 'user', watched)) do
        local amount = GetAmount(item.effect, watched)

        if not item.isCertain or amount == nil then
            return
        end

        total = total + math.max(0, amount)
    end

    total = math.min(total, watched.user.lackingMana)

    if total > 0 or watched.user.gainedMana > 5 then
        Judge(results, ability, 'mana that the user gets', IsClose(watched.user.gainedMana, total, 5), total, watched.user.gainedMana)
    end
end

local function JudgeMana(results, ability, watched)
    local total = 0

    for _, item in ipairs(Predict('mana', 'victim', watched)) do
        local amount = GetAmount(item.effect, watched)

        if not item.isCertain or amount == nil then
            return
        end

        total = total - amount
    end

    total = math.min(total, watched.victim.firstMana)

    if total > 0 or watched.victim.lostMana > 20 then
        Judge(results, ability, 'mana that the victim loses', IsClose(watched.victim.lostMana, total, 5), total, watched.victim.lostMana)
    end
end

local function JudgeMoves(results, ability, watched)
    for _, who in ipairs({ 'victim', 'user' }) do
        local pushes, moves = Predict('push', who, watched), Predict('move', who, watched)
        local distance = Vector3.Distance2D(watched[who].position, watched[who].lastPosition or watched[who].position)

        local isCertain = true
        local amount = 0

        for _, item in ipairs(pushes) do
            -- What Is Drawn To A Place At Which It Stands Already Stays There
            local part = not (item.effect.around == 'target' and watched[who] == watched.target) and GetAmount(item.effect, watched) or nil

            isCertain = isCertain and item.isCertain and part ~= nil
            amount = amount + math.abs(part or 0)
        end

        if #pushes > 0 and #moves == 0 and not isCertain then
            Echo(('Knowledge: %s: the push of the %s is not certain: known are %.0f, got %.0f'):format(ability:GetTypeName(), who, amount, distance))
        elseif #pushes > 0 and #moves == 0 then

            Judge(results, ability, 'push of the ' .. who, IsClose(distance, amount, jostling), amount, distance)
        elseif #moves > 0 or distance > jostling then
            Judge(results, ability, 'move of the ' .. who, #moves > 0 and distance > jostling, #moves > 0, distance)
        end
    end
end

-- Returns The Kinds Of All Units Near The Places, By The Numbers With Which "Testing" Knows Them
local function ListUnits()
    local typeNames = {}

    for entityID = 0, highestEntityID do
        if Testing.GameEntityExists(entityID) then
            local isUnit, information = pcall(Testing.GetEntityInfo, entityID)

            -- The Camps Of The Jungle Fill Again Now And Then
            if isUnit and not information.typeName:find('^Neutral_') and information.typeName ~= 'Gadget_Stacking_Camp' and Vector3.Distance2D(Vector3.Create(information.position.x, information.position.y), places[1]) < widestUse then
                typeNames[entityID] = information.typeName
            end
        end
    end

    return typeNames
end

-- Compares The Units That Have Come With The Ones That The Reader Names
local function JudgeSummons(results, ability, watched, formerUnits)
    local expected, actual = {}, {}

    for _, item in ipairs(Predict('summon', 'user', watched)) do
        expected[item.effect.unit or 'a copy'] = true
    end

    for entityID, typeName in pairs(ListUnits()) do
        if formerUnits[entityID] == nil then
            actual[typeName] = true
        end
    end

    for typeName in pairs(watched.newUnits) do
        actual[typeName] = true
    end

    for typeName in pairs(expected) do
        Judge(results, ability, 'summoned unit', actual[typeName] ~= nil, typeName, actual)
        actual[typeName] = nil
    end

    if next(actual) ~= nil then
        Echo(('Knowledge: %s: units that no effect names: %s'):format(ability:GetTypeName(), Describe(actual)))
    end
end

local function DeleteNewUnits(formerUnits)
    for entityID in pairs(ListUnits()) do
        if formerUnits[entityID] == nil then
            Testing.Delete(entityID)
        end
    end

    coroutine.yield()
end

-- Puts The Three Heroes Where The Next Ability Is Used, Healthy And Without Any State, And Leaves Nothing Else There
local function Prepare(place, distance, watched, formerUnits)
    DeleteNewUnits(formerUnits)

    local positions = { user = place, [watched.targetName] = place + Vector3.Create(distance, 0), [watched.targetName == 'victim' and 'ally' or 'victim'] = place + Vector3.Create(distance, 120) }

    for who, position in pairs(positions) do
        local entityID = watched[who .. 'ID']

        if not watched[who].unit:IsAlive() then
            Testing.RespawnHero(entityID)
        end

        Testing.ClearStates(entityID)
        Testing.Refresh(entityID)
        Testing.OrderHold(entityID)
        Testing.SetPosition(entityID, position.x, position.y)
    end
end

-- Returns The Rest Of A Cooldown, Which Is Over For An Item That Is Used Up
local function GetRemainingCooldown(ability)
    return (ability.GetActualRemainingCooldownTime or ability.GetRemainingCooldownTime)(ability) or 0
end

-- Has The User Use One Of Its Abilities Or Items On A Hero That Stands Still, Or Attack This Hero, And Compares What Comes Of It With What The Reader Says
local function TryAbility(results, watched, ability, place, formerUnits, trigger)
    local user = watched.user.unit

    if unusedAbilities[ability:GetTypeName()] or ability:GetLevel() == 0 or ability.IsDisabled ~= nil and ability:IsDisabled() then
        return
    end

    local use = trigger == nil and object.knowledge.GetUse(ability) or trigger
    local reading = object.knowledge.Read(ability:GetTypeName())

    if use == 'passive' then
        return
    end

    local targets = reading.targets or ''
    local isForAllies = use ~= 'self' and use ~= 'toggle' and (targets:find('ally', 1, true) or targets:find('friendly', 1, true)) and not targets:find('enemy', 1, true)

    watched.trigger = trigger
    watched.effects = object.knowledge.GetEffects(ability)
    -- What Goes Off Straight Ahead Of The Hero Does So At The Distance Of Its Range
    watched.reach = use == 'self' and ability:GetRange() > 0 and ability:GetRange() or nil
    watched.targetName = isForAllies and 'ally' or 'victim'
    watched.distance = trigger == nil and ChooseDistance(ability, use, watched.effects) or 130
    Prepare(place, watched.distance, watched, formerUnits)
    -- Whoever Has All Its Health Cannot Be Healed
    Testing.DamageEntity(watched.userID, user:GetMaxHealth() / 2)

    -- States That Were Taken Away, And Units That Were Deleted, Are Gone Only In The Next Steps
    for _ = 1, 10 do
        coroutine.yield()
    end

    for _, who in ipairs({ 'user', 'ally', 'victim' }) do
        watched[who] = StartWatching(watched[who].unit)
    end

    watched.target = watched[watched.targetName]
    watched.newUnits = {}
    watched.user.states = {}

    -- Those That It Has Already Do Not Come From The Use
    WatchUser(watched)
    watched.user.events = {}

    local mana = user:GetMana()
    local deadline = HoN.GetGameTime() + 3000

    local function HasBegun()
        if trigger == nil then
            -- The Cooldown Begins When The Cast Takes Effect
            return not ability:IsValid() or GetRemainingCooldown(ability) > 0 or user:GetMana() < mana or use == 'toggle' and ability:IsAutoCasting()
        end

        return watched.victim.events[1] ~= nil
    end

    if trigger == nil then
        UseAbility(user, ability, use, watched.target.unit)
    else
        Testing.OrderAttack(watched.userID, watched.victimID)
    end

    while not HasBegun() and HoN.GetGameTime() < deadline do
        coroutine.yield()
    end

    if HoN.GetGameTime() >= deadline then
        Judge(results, ability, 'use', false, 'one', 'none')

        return
    end

    local remaining = GetRemainingCooldown(ability)

    watched.time = HoN.GetGameTime() - (trigger == nil and remaining > 0 and ability:GetCooldownTime() - remaining or HoN.GetFrameLength())
    watched.duration = 1000

    if trigger ~= nil then
        Testing.OrderHold(watched.userID)
        watched.time = watched.victim.events[1].TimeStamp
    end

    if ability:GetDeferChannelCost() then
        watched.time = watched.time - (ability:GetChannelTime() or 0)
    end

    for _, who in ipairs({ 'user', 'ally', 'victim' }) do
        for _, kind in ipairs({ 'damage', 'heal', 'mana', 'state', 'push', 'move' }) do
            for _, item in ipairs(Predict(kind, who, watched)) do
                watched.duration = math.max(watched.duration, item.finish + 500)
            end
        end
    end

    watched.duration = math.min(watched.duration, longestWatch)

    while HoN.GetGameTime() <= watched.time + watched.duration do
        WatchUser(watched)
        Watch(watched.user)
        Watch(watched.ally)
        Watch(watched.victim)
        coroutine.yield()
    end

    if use == 'toggle' then
        object:OrderAbility(ability)
    end

    JudgeDamage(results, ability, watched)
    JudgeHealing(results, ability, watched, 'victim')
    JudgeHealing(results, ability, watched, 'ally')
    JudgeHealing(results, ability, watched, 'user')
    JudgeMana(results, ability, watched)
    JudgeManaOfUser(results, ability, watched)
    JudgeStates(results, ability, watched, 'victim')
    JudgeStates(results, ability, watched, 'ally')
    JudgeStates(results, ability, watched, 'user')
    JudgeDisables(results, ability, watched, 'victim')
    JudgeDisables(results, ability, watched, 'ally')
    JudgeDisables(results, ability, watched, 'user')
    JudgeMoves(results, ability, watched)
    JudgeSummons(results, ability, watched, formerUnits)
end

-- Compares What The API Says About An Ability Of The Bot With What The Reader Says About Its Level
local function JudgeCosts(results, ability)
    local modifiers = {}

    for modifier in pairs(object.knowledge.Read(ability:GetTypeName()).modifiers) do
        modifiers[modifier] = ability:HasModifierKey(modifier) or nil
    end

    local reading = object.knowledge.Read(ability:GetTypeName(), modifiers)
    local level = ability:GetLevel()
    local calls = { cooldown = 'GetCooldownTime', manaCost = 'GetManaCost', range = 'GetRange', castTime = 'GetCastTime', castActionTime = 'GetCastActionTime', channelTime = 'GetChannelTime' }

    -- An Item With One Level Has None For The API
    Judge(results, ability, 'levels', reading.levels == math.max(1, ability:GetMaxLevel()), ability:GetMaxLevel(), reading.levels)

    if level > 0 then
        for field, call in pairs(calls) do
            local actual = reading[field] ~= nil and reading[field][math.min(level, #reading[field])] or 0

            Judge(results, ability, field, IsClose(actual, ability[call](ability), 1), ability[call](ability), actual)
        end
    end
end

-- Returns A Hero Of The Bot That Nobody Has Picked, With Its Number, Once It Has Learned Its Abilities
local function MakeUser(heroName, place)
    local entityID = Testing.SpawnUnit(heroName, object:GetPlayerID(), object:GetTeam(), place.x, place.y)

    coroutine.yield()
    Testing.RespawnHero(entityID)
    Testing.SetPosition(entityID, place.x, place.y)
    Testing.OrderHold(entityID)

    local user = WaitFor('"' .. heroName .. '" to come into sight', 5, function()
        for _, unit in pairs(HoN.GetUnitsInRadius(place, 50, heroes + alive)) do
            if unit:GetTypeName() == heroName then
                return unit
            end
        end
    end)

    for _ = 2, userLevel do
        Testing.LevelUp(entityID)
    end

    coroutine.yield()

    -- All Of Them To The Second Level, As Far As They Have One, Before Any Gets Another
    for level = 1, 2 do
        for slot = 0, lastAbilityPlace do
            local ability = user:GetAbility(slot)

            -- What A Passive One Adds To The Others Would Only Be In The Way
            if slot ~= 4 and ability ~= nil and object.knowledge.GetUse(ability) ~= 'passive' and ability:GetLevel() < level and ability:CanLevelUp() then
                ability:LevelUp()
                coroutine.yield()
            end
        end
    end

    return user, entityID
end

-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainGlaciusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainFlintBeastwoodBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainMagmusBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainPredatorBot@5 bots2:BrainGlaciusBot@5
-- Match: map:caldavar mode:bm allowduplicate:true bots1:BrainWitchSlayerBot@5 bots2:BrainGlaciusBot@5
function checks.Effects_Are_What_Happens()
    ClearMap()

    local results, costs = { count = 0, differences = {} }, { count = 0, differences = {} }
    local watched = {}
    local enemyBot = GetBots(object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam())[1]

    for who, bot in pairs({ ally = object, victim = enemyBot }) do
        local hero = WaitFor('the hero', 30, function() return bot:GetHeroUnit() end)

        watched[who] = { unit = hero, events = {} }
        watched[who .. 'ID'] = GetHeroID(bot)
        Replace(bot.brain, 'Act', function() end)
        Replace(bot, 'oncombatevent', function(_, event)
            event.physicalResistance, event.magicResistance = watched[who].physicalResistance or 0, watched[who].magicResistance or 0
            table.insert(watched[who].events, event)
        end)

        for _ = hero:GetLevel(), targetLevel - 1 do
            Testing.LevelUp(watched[who .. 'ID'])
        end
    end

    local formerUnits = ListUnits()

    formerUnits[watched.allyID], formerUnits[watched.victimID] = 'ally', 'victim'

    local botHeroName, lastUserID = watched.ally.unit:GetTypeName(), nil
    local userIDs = {}

    for heroName in usersByHero[botHeroName]:gmatch('%S+') do
        formerUnits[lastUserID or 0] = nil
        DeleteNewUnits(formerUnits)

        local user, userID = MakeUser(heroName, places[1])

        watched.user, watched.userID = { unit = user, events = {} }, userID
        formerUnits[userID], lastUserID = heroName, userID
        table.insert(userIDs, userID)

        for slot = 0, lastAbilityPlace do
            local ability = user:GetAbility(slot)

            if slot ~= 4 and ability ~= nil then
                JudgeCosts(costs, ability)
                TryAbility(results, watched, ability, places[slot % 2 + 1], formerUnits)
            end
        end
    end

    local trigger = 'attack'

    for itemName in itemsByHero[botHeroName]:gmatch('%S+') do
        Testing.GiveItem(watched.userID, itemName)

        local item = WaitFor('"' .. itemName .. '"', 5, function() return watched.user.unit:FindItemInInventory(itemName)[1] end)

        JudgeCosts(costs, item)
        TryAbility(results, watched, item, places[trigger and 1 or 2], formerUnits, trigger)
        trigger = nil
    end

    -- The Checks After This One Need The Place For Themselves; Some Of The Heroes Can Be Gone Already, Which "Delete" Takes For A Mistake
    for _, userID in ipairs(userIDs) do
        pcall(Testing.Delete, userID)
    end

    -- The Costs, The Times, And The Levels Would Hide A Mistake In What Happens
    for what, judged in pairs({ ['of the effects'] = results, ['of the costs, the times, and the levels'] = costs }) do
        for _, difference in ipairs(judged.differences) do
            Echo('Knowledge: ' .. difference)
        end

        Echo(('Knowledge: %s: %d of %d comparisons %s agree'):format(botHeroName, judged.count - #judged.differences, judged.count, what))
    end

    for _, judged in ipairs({ results, costs }) do
        local share = 1 - #judged.differences / judged.count

        if share < 0.95 then
            error(('only %.1f%% of %d comparisons agree, and the first difference is: %s'):format(share * 100, judged.count, judged.differences[1]))
        end
    end
end

local function Make(name, attributes, children)
    return { name = name, attributes = attributes, children = children or {} }
end

-- With A Made Up Ability, Since No Real One Notes Anybody Else When Its State Is Renewed
function checks.Renewal_Of_A_State_Does_Not_Change_What_The_State_Knows()
    local GetDefinition = HoN.GetDefinition

    local definitions = {
        Ability_Made_Up = Make('ability', { actiontype = 'target_entity', targetscheme = 'enemy_units' }, { Make('onimpact', {}, { Make('applystate', { name = 'State_Made_Up', duration = '1000' }) }) }),
        State_Made_Up = Make('state', {}, {
            Make('oninflict', {}, { Make('setproxy', { target = 'target_entity' }) }),
            Make('onrefresh', {}, { Make('setproxy', { target = 'source_entity' }), Make('heal', { a = '1', target = 'source_entity' }) }),
            Make('onexpired', {}, { Make('damage', { amount = '10', target = 'this_proxy_entity' }) })
        })
    }

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(object.knowledge, 'Update', function() end)
    Replace(HoN, 'GetDefinition', function(typeName) return definitions[typeName] or GetDefinition(typeName) end)

    local reading = object.knowledge.Read('Ability_Made_Up')

    Expect('whom the end of the state hurts', #reading.effects == 1 and reading.effects[1].on, 'target')
    Expect('what is not told', Describe(reading.unread), 'onrefresh')
end

-- With A Made Up Ability, Since No Real One Has All Of This
function checks.Modifiers_Replace_Only_What_They_May()
    local GetDefinition = HoN.GetDefinition

    local function MakeAura(name, state)
        return Make('aura', { name = name, state = state, radius = '100', targetscheme = 'enemy_units' })
    end

    local definitions = {
        Ability_Made_Up = Make('ability', { actiontype = 'no_target', maxlevel = '2', range = '100', manacost = '10' }, {
            MakeAura('named', 'State_1'), MakeAura(nil, 'State_2'),
            Make('modifier', { key = 'first', modpriority = '5', range = '200', maxlevel = '3' }, { MakeAura('named', 'State_3'), Make('onimpact', {}, { Make('heal', { a = '1', target = 'source_entity' }) }) }),
            Make('modifier', { key = 'second', modpriority = '5', range = '300' }, { MakeAura('named', 'State_4'), MakeAura(nil, 'State_5'), Make('onimpact', {}, { Make('heal', { a = '2', target = 'source_entity' }) }) }),
            Make('modifier', { key = 'third', modpriority = '0.5', manacost = '20', casttime = '300' })
        })
    }

    for index = 1, 5 do
        definitions['State_' .. index] = Make('state', { armor = tostring(-index) })
    end

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(object.knowledge, 'Update', function() end)
    Replace(HoN, 'GetDefinition', function(typeName) return definitions[typeName] or GetDefinition(typeName) end)

    local reading = object.knowledge.Read('Ability_Made_Up', { first = true, second = true, third = true })
    local armors, heals = {}, {}

    for _, effect in ipairs(reading.effects) do
        if effect.kind == 'heal' then
            table.insert(heals, effect.amount[1])
        else
            table.insert(armors, -effect.weakens.armor[1])
        end
    end

    table.sort(armors)

    Expect('the range, of which the first one with the priority stays', reading.range[1], 200)
    Expect('the cost, which a part of a priority does not change', reading.manaCost[1], 10)
    Expect('the time of the cast, which the ability itself does not have', reading.castTime[1], 300)
    Expect('the levels', reading.levels, 3)
    Expect('the healing, of which the last script counts', Describe(heals), '2')
    Expect('the auras, of which only one with the same name is replaced', Describe(armors), '{2 3 5}')
end

function checks.Modifier_With_The_Highest_Priority_Counts()
    local reading = object.knowledge.Read('Ability_Empath4', { Empath_Inside = true, ult_boost = true })

    Expect('how it is used from inside', reading.use, 'self')
    Expect('its cooldown from inside', Describe(reading.cooldown), '1500')
    Expect('its cooldown with the item alone', Describe(object.knowledge.Read('Ability_Empath4', { ult_boost = true }).cooldown), '30000')
    Expect('its cooldown without either', object.knowledge.Read('Ability_Empath4').cooldown[1], 100000)
end

function checks.Reading_Tells_Whose_Cooldowns_It_Shortens()
    for name, expected in pairs({
        Ability_Frosty1 = '{}',
        Ability_Javaras2 = '{Ability_Javaras2=true}',
        -- It Does So Where It Does Nothing Else, Because It Meets The Hero Itself, Or A Building
        Ability_Skrap2 = '{Ability_Skrap2=true}',
        Ability_Kane4 = '{Ability_Kane4=true}',
        -- Its Projectile Does So
        Ability_Goldenveil2 = '{Ability_Goldenveil2=true}',
        -- A State On The Hero Does So, For Two Other Abilities
        Ability_DrunkenMaster3 = '{Ability_DrunkenMaster1=true Ability_DrunkenMaster2=true}',
        -- Its State Only Knows The Places Of The Other Abilities
        Ability_Warchief4 = '{any=true}',
        Item_RestorationStone = '{Item_RestorationStone=true any=true}'
    }) do
        Expect('whose cooldowns ' .. name .. ' shortens', Describe(object.knowledge.Read(name).shortens), expected)
    end
end

function checks.Reading_Tells_Which_Levels_The_Hero_Needs()
    Expect('the levels for an ability', Describe(object.knowledge.Read('Ability_Frosty1').requiredLevel), '{1 3 5 7}')
    Expect('the levels for an ultimate ability', Describe(object.knowledge.Read('Ability_Frosty4').requiredLevel), '{6 11 16}')
    Expect('the levels for an item', object.knowledge.Read('Item_PostHaste').requiredLevel, nil)
end

function checks.Reading_Tells_Which_Copies_Can_Act()
    local function CanAct(typeName)
        local canAct = false

        for _, effect in ipairs(object.knowledge.Read(typeName).effects) do
            canAct = canAct or effect.isIllusion and effect.canAct or false
        end

        return canAct
    end

    -- Used In The Place Of The Hero, Or By A Hero That Has Died
    Expect('whether a copy of "Ability_Moira3" can act', CanAct('Ability_Moira3'), true)
    Expect('whether a copy of "Ability_Deadlift4" can act', CanAct('Ability_Deadlift4'), true)

    -- Goes On With What The Hero Was About To Do
    Expect('whether a copy of "Ability_Circe3" can act', CanAct('Ability_Circe3'), true)
    Expect('whether a copy of "Ability_Nomad2b" can act', CanAct('Ability_Nomad2b'), true)

    -- Only Walks And Attacks
    Expect('whether a copy of "Ability_Silhouette4" can act', CanAct('Ability_Silhouette4'), false)
    Expect('whether a copy of "Item_ManaBurn2" can act', CanAct('Item_ManaBurn2'), false)
end

-- With Two Made Up Abilities As Well, Since Every Target Scheme With Copies That The Game Has Is Known
function checks.Reading_Tells_Whose_Copies_Come()
    local GetDefinition = HoN.GetDefinition
    local mimic = Make('spawnmimic', { source = 'target_entity' })

    local definitions = {
        Ability_Made_Up_1 = Make('ability', { actiontype = 'target_entity', targetscheme = 'strangers' }, { Make('onimpact', {}, { mimic }) }),
        Ability_Made_Up_2 = Make('ability', { actiontype = 'no_target' }, { Make('onimpact', {}, { Make('areaofeffect', { radius = '100', targetscheme = 'strangers' }, { mimic }) }) })
    }

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(object.knowledge, 'Update', function() end)
    Replace(HoN, 'GetDefinition', function(typeName) return definitions[typeName] or GetDefinition(typeName) end)

    local function FindCopied(typeName)
        local copied = {}

        for _, effect in ipairs(object.knowledge.Read(typeName).effects) do
            if effect.isIllusion then
                copied[effect.copyOf or 'unknown'] = true
            end
        end

        return Describe(copied)
    end

    for name, expected in pairs({
        -- Some Do Not Say It, And Then Mean The Hero Itself
        Item_ManaBurn2 = '{self=true}',
        Ability_Moira3 = '{self=true}',
        Ability_Circe3 = '{self=true}',
        Ability_Nomad2b = '{self=true}',
        Ability_Circe4 = '{enemy=true}',
        -- It Can Be Used On Friends And On The Ground As Well, Where It Copies The Hero Itself
        Ability_Circe2 = '{ally=true enemy=true self=true}',
        -- Fallen Allies And Fallen Creeps
        Ability_Deadlift4 = '{ally=true unit=true}',
        Ability_Made_Up_1 = '{unknown=true}',
        Ability_Made_Up_2 = '{unknown=true}'
    }) do
        Expect('whose copies ' .. name .. ' brings', FindCopied(name), expected)
    end
end

function checks.Nobody_Has_To_Ask_For_What_Was_Not_Read_Yet()
    Replace(HoN.GetTeamBotBrain(), 'readings', {})

    Expect('whether it was read at first', object.knowledge.IsRead('Ability_Frosty1'), false)
    object.knowledge.Read('Ability_Frosty1')
    Expect('whether it was read afterwards', object.knowledge.IsRead('Ability_Frosty1'), true)
    Expect('whether another one was read', object.knowledge.IsRead('Ability_Frosty2'), false)
    Expect('whether it was read with a modifier', object.knowledge.IsRead('Ability_Frosty1', { ult_boost = true }), false)
end

function checks.Whoever_Can_Wait_Has_It_Read_Bit_By_Bit()
    -- One Definition Is The Most That Can Come On Top Of What Fits Into A Frame
    local name, mostSteps = 'Ability_KingKlout1', 60
    local knowledge, modifiers = object.knowledge, { ult_boost = true }
    local most, frames = 0, 0
    local Update = knowledge.Update

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Replace(knowledge.shared, 'readingAhead', nil)

    for _, bot in ipairs(GetBots(object:GetTeam())) do
        Replace(bot.knowledge, 'Update', function() end)
    end

    knowledge.ReadAhead(name, modifiers)
    Expect('whether it is there at once', knowledge.IsRead(name, modifiers), false)

    -- Whoever Has Asked Can Do With The Table What It Likes
    modifiers.ult_boost = nil

    WaitFor('the reading', 30, function()
        Update()
        most, frames = math.max(most, knowledge.shared.workDone), frames + 1

        return knowledge.IsRead(name, { ult_boost = true })
    end)

    Echo(('Knowledge: %s was read ahead in %d frames with at most %d steps'):format(name, frames, most))
    Expect('whether it took more than one frame', frames > 1, true)
    Expect('whether ' .. most .. ' steps fit into a frame', most <= mostSteps, true)

    local reading = Describe(knowledge.Read(name, { ult_boost = true }).effects)

    Replace(HoN.GetTeamBotBrain(), 'readings', {})
    Expect('whether it is what comes from reading it at once', reading == Describe(knowledge.Read(name, { ult_boost = true }).effects), true)
end

function checks.Ability_Is_Read_As_It_Is_Now()
    ClearMap()

    local enemyBot = GetBots(object:GetTeam() == HoN.GetLegionTeam() and HoN.GetHellbourneTeam() or HoN.GetLegionTeam())[1]
    local victim = WaitFor('the hero', 30, function() return enemyBot:GetHeroUnit() end)
    local victimID = GetHeroID(enemyBot)

    Replace(object.brain, 'Act', function() end)
    Replace(enemyBot.brain, 'Act', function() end)

    -- Each Of These Is Used On An Enemy, And Then Once More In Another Way While The Modifier Holds
    for heroName, second in pairs({
        -- Calls The Victim Back Before Its Time, Which Is Done By The End Of A State
        Hero_Gladiator = { slot = 1, modifier = 'gladiator_return', effects = '{}' },
        -- Strikes And Holds The Victim That Was Chosen With The First Use
        Hero_Berzerker = { slot = 0, modifier = 'Berzerker_Chain', effects = '{{amount=80 delay=0 kind=damage on=target type=Physical} {delay=0 disables={immobilised=true} duration=1500 kind=state on=target state=State_Berzerker_Ability1_Chained}}' }
    }) do
        local user, userID = MakeUser(heroName, places[1])
        local ability = user:GetAbility(second.slot)
        local name = ability:GetTypeName()

        Testing.ClearStates(victimID)
        Testing.Refresh(victimID)
        Testing.OrderHold(victimID)
        Testing.SetPosition(victimID, places[1].x + 300, places[1].y)
        WaitFor('the victim to come into sight', 5, function() return object:CanSeeUnit(victim) end)

        Expect('how ' .. name .. ' is used', object.knowledge.GetUse(ability), 'unit')
        object:OrderAbilityEntity(ability, victim)
        WaitFor('the second use of ' .. name, 5, function() return ability:HasModifierKey(second.modifier) end)
        Expect('how the second use of ' .. name .. ' is used', object.knowledge.GetUse(ability), 'self')

        local effects, unread = object.knowledge.GetEffects(ability)

        Expect('what the second use of ' .. name .. ' does', Describe(effects), second.effects)
        Expect('what else the second use of ' .. name .. ' does', Describe(unread), 'expirestate')
        WaitFor('the end of the second use of ' .. name, 15, function() return not ability:HasModifierKey(second.modifier) end)
        Expect('how ' .. name .. ' is used afterwards', object.knowledge.GetUse(ability), 'unit')
        Testing.Delete(userID)
        coroutine.yield()
    end
end
