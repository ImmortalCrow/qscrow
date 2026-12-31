pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * Standalone Pocket Pokémon Mini-Game engine for Cheatsheet (Super + /).
 * Completely independent of GitHub — persists locally in ~/.local/state/quickshell/user/pokegame.json.
 * Features: Starter choice, Tall Grass wild encounters, turn-based battles with type effectiveness,
 * catching Pokémon into a 6-slot Party + Pokédex, auto-evolutions, 8 Gym Leaders, PokéCenter heal,
 * PokéMart balls/candy, and lightweight on-demand pixel sprite caching (~2 KB per sprite).
 */
Singleton {
    id: root

    property bool loaded: false
    property bool hasStarted: false
    property int coins: 150
    property int balls: 8
    property int badgesEarned: 0
    property int wins: 0
    property int activeIdx: 0
    property var party: []          // [{ baseId, level, xp, hp, maxHp }]
    property var caughtIds: []      // Pokédex baseIds discovered
    property var spriteCache: ({})  // { "25": "/home/.../25.png" }

    // Active encounter state
    property bool inBattle: false
    property bool isGymBattle: false
    property int gymIndex: -1
    property var enemy: null        // { baseId, speciesId, name, type, color, move, level, hp, maxHp, isLegendary }
    property string battleLog: Translation.tr("Step into the tall grass or challenge a Gym Leader!")
    property bool playerHitFlash: false
    property bool enemyHitFlash: false

    readonly property var starterIds: [25, 4, 1, 7, 133, 447]

    readonly property var roster: [
        { baseId: 25,  name: "Pikachu",    type: "Electric", color: "#f6bd20", move: "Thunderbolt",  stages: [{ lv: 1, id: 25, name: "Pikachu" }, { lv: 22, id: 26, name: "Raichu" }] },
        { baseId: 4,   name: "Charmander", type: "Fire",     color: "#f08030", move: "Flamethrower", stages: [{ lv: 1, id: 4, name: "Charmander" }, { lv: 14, id: 5, name: "Charmeleon" }, { lv: 30, id: 6, name: "Charizard" }] },
        { baseId: 1,   name: "Bulbasaur",  type: "Grass",    color: "#78c850", move: "Solar Beam",   stages: [{ lv: 1, id: 1, name: "Bulbasaur" }, { lv: 14, id: 2, name: "Ivysaur" }, { lv: 28, id: 3, name: "Venusaur" }] },
        { baseId: 7,   name: "Squirtle",   type: "Water",    color: "#6890f0", move: "Hydro Pump",   stages: [{ lv: 1, id: 7, name: "Squirtle" }, { lv: 14, id: 8, name: "Wartortle" }, { lv: 30, id: 9, name: "Blastoise" }] },
        { baseId: 133, name: "Eevee",      type: "Dark",     color: "#8e7cc3", move: "Dark Pulse",   stages: [{ lv: 1, id: 133, name: "Eevee" }, { lv: 18, id: 197, name: "Umbreon" }] },
        { baseId: 447, name: "Riolu",      type: "Fighting", color: "#c03028", move: "Aura Sphere",  stages: [{ lv: 1, id: 447, name: "Riolu" }, { lv: 20, id: 448, name: "Lucario" }] },
        { baseId: 92,  name: "Gastly",     type: "Ghost",    color: "#705898", move: "Shadow Ball",  stages: [{ lv: 1, id: 92, name: "Gastly" }, { lv: 18, id: 93, name: "Haunter" }, { lv: 32, id: 94, name: "Gengar" }] },
        { baseId: 147, name: "Dratini",    type: "Dragon",   color: "#7038f8", move: "Dragon Pulse", stages: [{ lv: 1, id: 147, name: "Dratini" }, { lv: 22, id: 148, name: "Dragonair" }, { lv: 40, id: 149, name: "Dragonite" }] },
        { baseId: 280, name: "Ralts",      type: "Psychic",  color: "#f85888", move: "Psychic",      stages: [{ lv: 1, id: 280, name: "Ralts" }, { lv: 16, id: 281, name: "Kirlia" }, { lv: 26, id: 282, name: "Gardevoir" }] },
        { baseId: 656, name: "Froakie",    type: "Water",    color: "#4a90e2", move: "Water Shuriken", stages: [{ lv: 1, id: 656, name: "Froakie" }, { lv: 14, id: 657, name: "Frogadier" }, { lv: 30, id: 658, name: "Greninja" }] },
        { baseId: 443, name: "Gible",      type: "Dragon",   color: "#5c6bc0", move: "Dragon Claw",  stages: [{ lv: 1, id: 443, name: "Gible" }, { lv: 18, id: 444, name: "Gabite" }, { lv: 36, id: 445, name: "Garchomp" }] },
        { baseId: 246, name: "Larvitar",   type: "Rock",     color: "#b8a038", move: "Stone Edge",   stages: [{ lv: 1, id: 246, name: "Larvitar" }, { lv: 22, id: 247, name: "Pupitar" }, { lv: 40, id: 248, name: "Tyranitar" }] },
        { baseId: 374, name: "Beldum",     type: "Steel",    color: "#90a4ae", move: "Meteor Mash",  stages: [{ lv: 1, id: 374, name: "Beldum" }, { lv: 18, id: 375, name: "Metang" }, { lv: 36, id: 376, name: "Metagross" }] },
        { baseId: 155, name: "Cyndaquil",  type: "Fire",     color: "#ef6c00", move: "Lava Plume",   stages: [{ lv: 1, id: 155, name: "Cyndaquil" }, { lv: 14, id: 156, name: "Quilava" }, { lv: 30, id: 157, name: "Typhlosion" }] },
        { baseId: 158, name: "Totodile",   type: "Water",    color: "#29b6f6", move: "Aqua Tail",    stages: [{ lv: 1, id: 158, name: "Totodile" }, { lv: 16, id: 159, name: "Croconaw" }, { lv: 28, id: 160, name: "Feraligatr" }] },
        { baseId: 152, name: "Chikorita",  type: "Grass",    color: "#66bb6a", move: "Leaf Storm",   stages: [{ lv: 1, id: 152, name: "Chikorita" }, { lv: 14, id: 153, name: "Bayleef" }, { lv: 28, id: 154, name: "Meganium" }] },
        { baseId: 255, name: "Torchic",    type: "Fire",     color: "#ff7043", move: "Blaze Kick",   stages: [{ lv: 1, id: 255, name: "Torchic" }, { lv: 14, id: 256, name: "Combusken" }, { lv: 30, id: 257, name: "Blaziken" }] },
        { baseId: 258, name: "Mudkip",     type: "Water",    color: "#42a5f5", move: "Muddy Water",  stages: [{ lv: 1, id: 258, name: "Mudkip" }, { lv: 14, id: 259, name: "Marshtomp" }, { lv: 30, id: 260, name: "Swampert" }] },
        { baseId: 129, name: "Magikarp",   type: "Water",    color: "#26c6da", move: "Hydro Tail",   stages: [{ lv: 1, id: 129, name: "Magikarp" }, { lv: 16, id: 130, name: "Gyarados" }] },
        { baseId: 143, name: "Snorlax",    type: "Normal",   color: "#78909c", move: "Body Slam",    stages: [{ lv: 1, id: 143, name: "Snorlax" }] },
        { baseId: 778, name: "Mimikyu",    type: "Ghost",    color: "#9575cd", move: "Play Rough",   stages: [{ lv: 1, id: 778, name: "Mimikyu" }] },
        { baseId: 700, name: "Sylveon",    type: "Fairy",    color: "#f48fb1", move: "Moonblast",    stages: [{ lv: 1, id: 700, name: "Sylveon" }] },
        { baseId: 150, name: "Mewtwo",     type: "Psychic",  color: "#ba68c8", move: "Psystrike",    legendary: true, stages: [{ lv: 1, id: 150, name: "Mewtwo" }] },
        { baseId: 151, name: "Mew",        type: "Psychic",  color: "#f06292", move: "Psychic Nova", legendary: true, stages: [{ lv: 1, id: 151, name: "Mew" }] }
    ]

    readonly property var gyms: [
        { name: "Boulder", leader: "Brock",    icon: "hexagon",               color: "#a1887f", aceId: 246, level: 8,  reward: 120 },
        { name: "Cascade", leader: "Misty",    icon: "water_drop",            color: "#4fc3f7", aceId: 7,   level: 14, reward: 180 },
        { name: "Thunder", leader: "Lt.Surge", icon: "bolt",                  color: "#ffd54f", aceId: 25,  level: 20, reward: 240 },
        { name: "Rainbow", leader: "Erika",    icon: "spa",                   color: "#81c784", aceId: 1,   level: 26, reward: 300 },
        { name: "Soul",    leader: "Koga",     icon: "favorite",              color: "#f06292", aceId: 92,  level: 32, reward: 380 },
        { name: "Marsh",   leader: "Sabrina",  icon: "flare",                 color: "#ba68c8", aceId: 280, level: 38, reward: 460 },
        { name: "Volcano", leader: "Blaine",   icon: "local_fire_department", color: "#ff7043", aceId: 4,   level: 45, reward: 560 },
        { name: "Earth",   leader: "Giovanni", icon: "diamond",               color: "#4db6ac", aceId: 443, level: 52, reward: 750 }
    ]

    readonly property string trainerRank: {
        if (badgesEarned >= 8) return Translation.tr("Champion");
        if (badgesEarned >= 6) return Translation.tr("Elite Trainer");
        if (badgesEarned >= 4) return Translation.tr("Ace Trainer");
        if (badgesEarned >= 2) return Translation.tr("Gym Challenger");
        return Translation.tr("Rookie Trainer");
    }

    readonly property var nextGym: badgesEarned < gyms.length ? gyms[badgesEarned] : gyms[gyms.length - 1]

    function findSpecies(baseId) {
        for (let i = 0; i < roster.length; i++) {
            if (roster[i].baseId === baseId) return roster[i];
        }
        return roster[0];
    }

    function resolveStage(baseId, level) {
        const sp = findSpecies(baseId);
        let stage = sp.stages[0];
        let nextEvoLv = 0;
        for (let i = 0; i < sp.stages.length; i++) {
            if (level >= sp.stages[i].lv) stage = sp.stages[i];
            else if (nextEvoLv === 0) nextEvoLv = sp.stages[i].lv;
        }
        return { sp: sp, stage: stage, nextEvoLv: nextEvoLv };
    }

    function calcMaxHp(level) {
        return Math.round(24 + level * 4.2);
    }

    function xpNeeded(level) {
        return Math.round(35 + level * level * 2.2);
    }

    function spriteUrlFor(speciesId) {
        const p = root.spriteCache[String(speciesId)] || "";
        return p ? ("file://" + p) : "";
    }

    readonly property var enrichedParty: {
        const out = [];
        for (let i = 0; i < root.party.length; i++) {
            const mon = root.party[i];
            const info = root.resolveStage(mon.baseId, mon.level);
            const need = root.xpNeeded(mon.level);
            out.push({
                idx: i,
                baseId: mon.baseId,
                speciesId: info.stage.id,
                name: info.stage.name,
                type: info.sp.type,
                color: info.sp.color,
                move: info.sp.move,
                level: mon.level,
                xp: mon.xp,
                xpNeed: need,
                xpRatio: Math.max(0.04, Math.min(1.0, mon.xp / Math.max(1, need))),
                hp: mon.hp,
                maxHp: mon.maxHp,
                hpRatio: Math.max(0.0, Math.min(1.0, mon.hp / Math.max(1, mon.maxHp))),
                nextEvoLv: info.nextEvoLv,
                spriteUrl: root.spriteUrlFor(info.stage.id)
            });
        }
        return out;
    }

    readonly property var activeMon: enrichedParty.length > 0
        ? enrichedParty[Math.max(0, Math.min(enrichedParty.length - 1, root.activeIdx))]
        : null

    function typeMultiplier(atkType, defType) {
        const strong = {
            Fire:     ["Grass", "Steel"],
            Water:    ["Fire", "Rock"],
            Grass:    ["Water", "Rock"],
            Electric: ["Water"],
            Fighting: ["Normal", "Rock", "Dark", "Steel"],
            Ghost:    ["Psychic", "Ghost"],
            Psychic:  ["Fighting"],
            Dragon:   ["Dragon"],
            Fairy:    ["Dragon", "Dark", "Fighting"],
            Rock:     ["Fire"],
            Dark:     ["Psychic", "Ghost"]
        };
        const weak = {
            Fire:     ["Water", "Rock", "Dragon"],
            Water:    ["Grass", "Dragon"],
            Grass:    ["Fire", "Steel", "Dragon"],
            Electric: ["Grass", "Dragon"],
            Fighting: ["Psychic", "Fairy", "Ghost"],
            Normal:   ["Rock", "Steel", "Ghost"]
        };
        if (strong[atkType] && strong[atkType].indexOf(defType) >= 0) return 1.55;
        if (weak[atkType] && weak[atkType].indexOf(defType) >= 0) return 0.65;
        return 1.0;
    }

    // ─── Game Actions ───
    function chooseStarter(baseId) {
        const hp = calcMaxHp(5);
        root.party = [{ baseId: baseId, level: 5, xp: 0, hp: hp, maxHp: hp }];
        root.caughtIds = [baseId];
        root.activeIdx = 0;
        root.coins = 150;
        root.balls = 8;
        root.badgesEarned = 0;
        root.wins = 0;
        root.hasStarted = true;
        root.inBattle = false;
        root.enemy = null;
        const sp = findSpecies(baseId);
        root.battleLog = Translation.tr("%1 joined your adventure! Explore Tall Grass to battle & catch!").arg(sp.name);
        root.prefetchActiveSprites();
        root.saveState();
    }

    function selectActive(idx) {
        if (idx < 0 || idx >= root.party.length) return;
        if (root.party[idx].hp <= 0 && root.inBattle) {
            root.battleLog = Translation.tr("That Pokémon needs healing first!");
            return;
        }
        root.activeIdx = idx;
        if (root.inBattle) {
            const mon = root.enrichedParty[idx];
            root.battleLog = Translation.tr("Go, %1!").arg(mon.name);
        }
        root.saveState();
    }

    function healParty() {
        const next = root.party.map(m => {
            const maxHp = root.calcMaxHp(m.level);
            return Object.assign({}, m, { hp: maxHp, maxHp: maxHp });
        });
        root.party = next;
        if (!root.inBattle) {
            root.battleLog = Translation.tr("PokéCenter restored your entire team to full HP!");
        }
        root.saveState();
    }

    function buyBall() {
        if (root.coins < 50) {
            root.battleLog = Translation.tr("Need 50₽ to buy a Pokéball! Win battles to earn PokéCoins.");
            return;
        }
        root.coins -= 50;
        root.balls += 1;
        root.battleLog = Translation.tr("Bought 1 Pokéball! (%1 total)").arg(root.balls);
        root.saveState();
    }

    function buyCandy() {
        if (!root.hasStarted || root.party.length === 0) return;
        if (root.coins < 120) {
            root.battleLog = Translation.tr("Need 120₽ for a Rare Candy!");
            return;
        }
        root.coins -= 120;
        const idx = Math.max(0, Math.min(root.party.length - 1, root.activeIdx));
        const mon = root.party[idx];
        const need = root.xpNeeded(mon.level);
        root._grantXp(idx, need);
        root.saveState();
    }

    function exploreTallGrass() {
        if (!root.hasStarted || root.party.length === 0) return;
        if (!root._ensureAliveLead()) {
            root.healParty();
        }
        const leadLv = root.party[root.activeIdx].level;
        const pool = root.roster.filter(r => !r.legendary || root.badgesEarned >= 5);
        const pick = pool[Math.floor(Math.random() * pool.length)];
        const lv = Math.max(3, Math.min(80, leadLv + Math.floor(Math.random() * 5) - 2));
        const info = root.resolveStage(pick.baseId, lv);
        const maxHp = root.calcMaxHp(lv);
        root.enemy = {
            baseId: pick.baseId,
            speciesId: info.stage.id,
            name: info.stage.name,
            type: pick.type,
            color: pick.color,
            move: pick.move,
            level: lv,
            hp: maxHp,
            maxHp: maxHp,
            isLegendary: Boolean(pick.legendary)
        };
        root.isGymBattle = false;
        root.gymIndex = -1;
        root.inBattle = true;
        root.battleLog = Translation.tr("A wild %1 (Lv.%2) appeared!").arg(info.stage.name).arg(lv);
        root.fetchSprites([info.stage.id]);
    }

    function challengeGym() {
        if (!root.hasStarted || root.party.length === 0) return;
        if (!root._ensureAliveLead()) root.healParty();
        const gIdx = Math.min(root.badgesEarned, root.gyms.length - 1);
        const gym = root.gyms[gIdx];
        const info = root.resolveStage(gym.aceId, gym.level);
        const maxHp = Math.round(root.calcMaxHp(gym.level) * 1.25);
        root.enemy = {
            baseId: gym.aceId,
            speciesId: info.stage.id,
            name: `${gym.leader}'s ${info.stage.name}`,
            type: info.sp.type,
            color: info.sp.color,
            move: info.sp.move,
            level: gym.level,
            hp: maxHp,
            maxHp: maxHp,
            isLegendary: false
        };
        root.isGymBattle = true;
        root.gymIndex = gIdx;
        root.inBattle = true;
        root.battleLog = Translation.tr("Gym Leader %1 sent out %2 (Lv.%3)!").arg(gym.leader).arg(info.stage.name).arg(gym.level);
        root.fetchSprites([info.stage.id]);
    }

    function _ensureAliveLead() {
        if (root.party.length === 0) return false;
        if (root.party[root.activeIdx]?.hp > 0) return true;
        for (let i = 0; i < root.party.length; i++) {
            if (root.party[i].hp > 0) {
                root.activeIdx = i;
                return true;
            }
        }
        return false;
    }

    function _grantXp(slotIdx, amount) {
        const next = root.party.slice();
        const m = Object.assign({}, next[slotIdx]);
        const beforeName = root.resolveStage(m.baseId, m.level).stage.name;
        m.xp += amount;
        let leveled = false;
        while (m.level < 100 && m.xp >= root.xpNeeded(m.level)) {
            m.xp -= root.xpNeeded(m.level);
            m.level += 1;
            const newMax = root.calcMaxHp(m.level);
            m.hp = Math.min(newMax, m.hp + (newMax - m.maxHp) + 4);
            m.maxHp = newMax;
            leveled = true;
        }
        next[slotIdx] = m;
        root.party = next;
        const afterInfo = root.resolveStage(m.baseId, m.level);
        if (afterInfo.stage.name !== beforeName) {
            root.battleLog = Translation.tr("What?! %1 evolved into %2 (Lv.%3)!").arg(beforeName).arg(afterInfo.stage.name).arg(m.level);
            root.fetchSprites([afterInfo.stage.id]);
        } else if (leveled) {
            root.battleLog = Translation.tr("%1 grew to Lv.%2! (+%3 XP)").arg(afterInfo.stage.name).arg(m.level).arg(amount);
        }
    }

    function playerAttack(useSpecial) {
        if (!root.inBattle || !root.enemy || !root.activeMon) return;
        const lead = root.activeMon;
        if (lead.hp <= 0) {
            root.battleLog = Translation.tr("%1 fainted! Switch Pokémon or heal.").arg(lead.name);
            return;
        }
        const mult = useSpecial ? root.typeMultiplier(lead.type, root.enemy.type) : 1.0;
        const base = (useSpecial ? 9.5 : 7.0) + lead.level * 1.15;
        const variance = 0.88 + Math.random() * 0.24;
        const dmg = Math.max(3, Math.round(base * mult * variance));

        const en = Object.assign({}, root.enemy, { hp: Math.max(0, root.enemy.hp - dmg) });
        root.enemy = en;
        root.enemyHitFlash = true;
        flashResetTimer.restart();

        const moveName = useSpecial ? lead.move : Translation.tr("Quick Tackle");
        let effNote = "";
        if (mult > 1.2) effNote = " " + Translation.tr("Super effective!");
        else if (mult < 0.8) effNote = " " + Translation.tr("Not very effective...");

        if (en.hp <= 0) {
            root.inBattle = false;
            root.wins += 1;
            const xpGain = Math.round(28 + en.level * 9 * (root.isGymBattle ? 1.8 : 1.0));
            const coinGain = root.isGymBattle ? root.gyms[root.gymIndex].reward : Math.round(22 + en.level * 3);
            root.coins += coinGain;
            if (Math.random() < 0.35) root.balls += 1;

            if (root.isGymBattle && root.gymIndex >= root.badgesEarned) {
                root.badgesEarned = Math.min(root.gyms.length, root.gymIndex + 1);
                root.battleLog = Translation.tr("Victory! Earned the %1 Badge + %2₽ + %3 XP!")
                    .arg(root.gyms[root.gymIndex].name).arg(coinGain).arg(xpGain);
            } else {
                root.battleLog = Translation.tr("%1 fainted! Gained %2 XP & %3₽!").arg(en.name).arg(xpGain).arg(coinGain);
            }
            root._grantXp(root.activeIdx, xpGain);
            root.saveState();
            return;
        }

        // Enemy counter-attack
        root._enemyTurn(Translation.tr("%1 used %2 (-%3 HP).%4").arg(lead.name).arg(moveName).arg(dmg).arg(effNote));
    }

    function throwPokeball() {
        if (!root.inBattle || !root.enemy) return;
        if (root.isGymBattle) {
            root.battleLog = Translation.tr("You can't catch a Gym Leader's Pokémon!");
            return;
        }
        if (root.balls <= 0) {
            root.battleLog = Translation.tr("Out of Pokéballs! Buy more for 50₽.");
            return;
        }
        root.balls -= 1;
        const hpRatio = root.enemy.hp / Math.max(1, root.enemy.maxHp);
        const catchChance = Math.min(0.92, Math.max(0.24, (1.0 - hpRatio * 0.72) * (root.enemy.isLegendary ? 0.55 : 0.95)));
        if (Math.random() <= catchChance) {
            const en = root.enemy;
            if (root.caughtIds.indexOf(en.baseId) < 0) {
                root.caughtIds = root.caughtIds.concat([en.baseId]);
            }
            const newHp = root.calcMaxHp(en.level);
            if (root.party.length < 6) {
                root.party = root.party.concat([{ baseId: en.baseId, level: en.level, xp: 0, hp: newHp, maxHp: newHp }]);
                root.battleLog = Translation.tr("Gotcha! %1 joined your party!").arg(en.name);
            } else {
                root.coins += 65;
                root.battleLog = Translation.tr("Gotcha! %1 registered in Pokédex (+65₽ bonus)!").arg(en.name);
            }
            root.inBattle = false;
            root.enemy = null;
            root.prefetchActiveSprites();
            root.saveState();
        } else {
            root._enemyTurn(Translation.tr("Oh no! %1 broke free!").arg(root.enemy.name));
        }
    }

    function releaseFromParty(idx) {
        if (root.party.length <= 1 || idx < 0 || idx >= root.party.length) return;
        if (root.inBattle) return;
        const next = root.party.filter((_, i) => i !== idx);
        root.party = next;
        root.activeIdx = Math.max(0, Math.min(next.length - 1, root.activeIdx));
        root.saveState();
    }

    function runAway() {
        if (!root.inBattle) return;
        root.inBattle = false;
        root.enemy = null;
        root.battleLog = Translation.tr("Got away safely!");
    }

    function _enemyTurn(prefixMsg) {
        if (!root.inBattle || !root.enemy || !root.activeMon) return;
        const en = root.enemy;
        const lead = root.activeMon;
        const mult = root.typeMultiplier(en.type, lead.type);
        const dmg = Math.max(2, Math.round((6.5 + en.level * 0.95) * mult * (0.85 + Math.random() * 0.25)));

        const next = root.party.slice();
        const cur = Object.assign({}, next[root.activeIdx]);
        cur.hp = Math.max(0, cur.hp - dmg);
        next[root.activeIdx] = cur;
        root.party = next;
        root.playerHitFlash = true;
        flashResetTimer.restart();

        if (cur.hp <= 0) {
            if (root._ensureAliveLead()) {
                root.battleLog = Translation.tr("%1 fainted! Go, %2!").arg(lead.name).arg(root.activeMon.name);
            } else {
                root.inBattle = false;
                root.enemy = null;
                root.healParty();
                root.battleLog = Translation.tr("Your team fainted! Rushed back to PokéCenter & fully healed.");
            }
        } else {
            root.battleLog = `${prefixMsg}  ${Translation.tr("%1 countered (-%2 HP)!").arg(en.name).arg(dmg)}`;
        }
        root.saveState();
    }

    Timer {
        id: flashResetTimer
        interval: 220
        onTriggered: {
            root.playerHitFlash = false;
            root.enemyHitFlash = false;
        }
    }

    // ─── On-demand sprite caching (~2 KB per sprite) ───
    property var _queuedSpriteIds: []

    function prefetchActiveSprites() {
        const ids = root.starterIds.slice();
        for (const m of root.enrichedParty) {
            if (ids.indexOf(m.speciesId) < 0) ids.push(m.speciesId);
        }
        if (root.enemy && ids.indexOf(root.enemy.speciesId) < 0) {
            ids.push(root.enemy.speciesId);
        }
        root.fetchSprites(ids);
    }

    function fetchSprites(idList) {
        const missing = [];
        for (const raw of (idList || [])) {
            const s = String(raw);
            if (!root.spriteCache[s] && missing.indexOf(s) < 0) missing.push(s);
        }
        if (missing.length === 0) return;
        if (spriteProc.running) {
            root._queuedSpriteIds = Array.from(new Set(root._queuedSpriteIds.concat(missing)));
            return;
        }
        const cacheDir = `${FileUtils.trimFileProtocol(Directories.cache)}/poketeam`;
        const script = `${FileUtils.trimFileProtocol(Directories.scriptPath)}/poketeam/fetch_sprite.py`;
        spriteProc.command = ["python3", script, cacheDir].concat(missing);
        spriteProc.running = true;
    }

    Process {
        id: spriteProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const obj = JSON.parse(text.trim() || "{}");
                    if (Object.keys(obj).length > 0) {
                        root.spriteCache = Object.assign({}, root.spriteCache, obj);
                    }
                } catch (e) {}
            }
        }
        onExited: () => {
            if (root._queuedSpriteIds.length > 0) {
                const next = root._queuedSpriteIds.slice();
                root._queuedSpriteIds = [];
                root.fetchSprites(next);
            }
        }
    }

    // ─── Local Persistence (~/.local/state/quickshell/user/pokegame.json) ───
    readonly property string savePath: `${FileUtils.trimFileProtocol(Directories.state)}/user/pokegame.json`
    property bool _writing: false

    function saveState() {
        const payload = {
            hasStarted: root.hasStarted,
            coins: root.coins,
            balls: root.balls,
            badgesEarned: root.badgesEarned,
            wins: root.wins,
            activeIdx: root.activeIdx,
            party: root.party,
            caughtIds: root.caughtIds
        };
        root._writing = true;
        saveFile.setText(JSON.stringify(payload));
        clearWriteTimer.restart();
    }

    Timer {
        id: clearWriteTimer
        interval: 250
        onTriggered: root._writing = false
    }

    FileView {
        id: saveFile
        path: root.savePath
        onLoaded: {
            if (root._writing) return;
            try {
                const obj = JSON.parse(text() || "{}");
                if (obj && obj.hasStarted && Array.isArray(obj.party) && obj.party.length > 0) {
                    root.hasStarted = true;
                    root.coins = Number(obj.coins) || 150;
                    root.balls = Number(obj.balls) || 8;
                    root.badgesEarned = Number(obj.badgesEarned) || 0;
                    root.wins = Number(obj.wins) || 0;
                    root.activeIdx = Number(obj.activeIdx) || 0;
                    root.party = obj.party;
                    root.caughtIds = Array.isArray(obj.caughtIds) ? obj.caughtIds : [];
                }
            } catch (e) {}
            root.loaded = true;
            root.prefetchActiveSprites();
        }
        onLoadFailed: (error) => {
            if (error === FileViewError.FileNotFound) {
                root._writing = true;
                saveFile.setText("{}");
                clearWriteTimer.restart();
            }
            root.loaded = true;
            root.prefetchActiveSprites();
        }
    }
}
