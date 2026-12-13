-- Sample data for the preview: one alchemist on the RP ruleset, a few crafters, and
-- orders in every state. Names of spells and items stand in for what the client returns,
-- in the language the preview runs in (FOS_LOCALE).

local CHINESE = ({ zhCN = true, zhTW = true })[os.getenv("FOS_LOCALE") or "zhCN"]
local function t(zh, en) return CHINESE and zh or en end

local me = t("莱拉 灰林", "Lyra Ashford")
local ERIN, MORTON, SONYA = t("艾琳 铁砧", "Erin Ironanvil"), t("莫顿 星火", "Morton Starfire"), t("索娅 风语", "Sonya Windsong")
local KARL = t("卡尔 鹰眼", "Karl Hawkeye")
local ENCH, TAIL, ALCH, COOK = t("附魔", "Enchanting"), t("裁缝", "Tailoring"), t("炼金术", "Alchemy"), t("烹饪", "Cooking")

local spells = {
  [1248805] = t("附魔武器 - 启示", "Enchant Weapon - Revelation"), [13644] = t("附魔靴子 - 次级耐力", "Enchant Boots - Minor Stamina"), [7418] = t("附魔护腕 - 初级生命", "Enchant Bracer - Minor Health"),
  [3755] = t("亚麻布包", "Linen Bag"), [3757] = t("毛料背包", "Woolen Bag"), [2330] = t("初级治疗药水", "Minor Healing Potion"), [3170] = t("弱效巨魔之血药水", "Weak Troll's Blood Elixir"),
  [2538] = t("烤狼肉", "Roasted Wolf Meat"),
}

local items = {
  [11083] = t("灵魂之尘", "Soul Dust"), [11084] = t("大块微光碎片", "Large Glimmering Shard"), [11082] = t("强效星界精华", "Greater Astral Essence"), [249409] = t("天蓝染料", "Azure Dye"),
  [249410] = t("硫酸", "Vitriol"), [10940] = t("奇异之尘", "Strange Dust"), [2589] = t("亚麻布", "Linen Cloth"), [2592] = t("毛料", "Wool Cloth"), [2320] = t("粗线", "Coarse Thread"),
  [2321] = t("细线", "Fine Thread"), [765] = t("银叶草", "Silverleaf"), [2447] = t("宁神花", "Peacebloom"), [3371] = t("空瓶", "Empty Vial"), [2449] = t("地根草", "Earthroot"),
  [2672] = t("狼肉", "Stringy Wolf Meat"), [2678] = t("温和香料", "Mild Spices"),
}

local mats = {
  [1248805] = { { 11083, 8 }, { 11084, 6 }, { 11082, 2 }, { 249409, 2 }, { 249410, 4 } },
  [13644] = { { 11083, 1 } }, [7418] = { { 10940, 1 } },
  [3755] = { { 2589, 6 }, { 2320, 3 } }, [3757] = { { 2592, 6 }, { 2321, 3 } },
  [2330] = { { 765, 1 }, { 2447, 1 }, { 3371, 1 } }, [3170] = { { 2449, 2 }, { 3371, 1 } },
  [2538] = { { 2672, 1 }, { 2678, 1 } },
}

local catalog = {
  [1248805] = ENCH, [13644] = ENCH, [7418] = ENCH, [3755] = TAIL, [3757] = TAIL,
  [2330] = ALCH, [3170] = ALCH, [2538] = COOK,
}

local function db(now)
  local function order(t)
    local o = {
      rev = 1, pub = 0, qty = 1, tip = 0, deliv = "M", own = {}, created = now - 3600,
      expires = now + 70 * 3600, meet = 0, digest = 0, when = "", note = "", acc = 0, _t = now - 600,
    }
    for k, v in pairs(t) do o[k] = v end
    return o
  end
  local orders = {}
  for _, o in ipairs({
    order({ id = "a0000001", state = "A", cust = me, crafter = ERIN, rid = 3757, qty = 2, tip = 30000,
      rev = 2, acc = 1, note = t("急用，越快越好", "Needed soon, the sooner the better") }),
    order({ id = "a0000002", state = "O", cust = me, crafter = "", pub = 1, rid = 1248805, tip = 150000,
      deliv = "T", when = t("每晚 8-11 点", "Evenings 8-11"), own = { 11083, 11084 } }),
    order({ id = "a0000003", state = "D", cust = me, crafter = MORTON, rid = 13644, tip = 20000,
      deliv = "T", rev = 3, acc = 1, created = now - 86400 }),
    order({ id = "a0000004", state = "O", cust = SONYA, crafter = me, rid = 2330, qty = 5, tip = 5000 }),
    order({ id = "a0000005", state = "O", cust = MORTON, crafter = "", pub = 1, rid = 3170, qty = 3, tip = 8000 }),
    order({ id = "a0000006", state = "A", cust = ERIN, crafter = me, rid = 2330, qty = 10, tip = 12000,
      deliv = "T", rev = 2, acc = 1, meet = now + 7200, when = t("周末下午", "Weekend afternoons") }),
  }) do
    o._ack = { [o.cust == me and o.crafter or o.cust] = o.rev }
    orders[o.id] = o
  end

  local function crafter(set, hash) return { recipes = set, hash = hash, seen = now - 300 } end
  return {
    catalog = catalog,
    mats = {},
    -- the profession windows' categories, in their order
    recipeMeta = {
      [1248805] = { c = "12", o = 1 }, [13644] = { c = "11", o = 2 }, [7418] = { c = "10", o = 3 },
      [3755] = { c = "20", o = 1 }, [3757] = { c = "20", o = 2 },
      [2330] = { c = "30", o = 1 }, [3170] = { c = "30", o = 2 }, [2538] = { c = "40", o = 1 },
    },
    categories = {
      ["12"] = { n = t("武器", "Weapon"), o = 1 }, ["11"] = { n = t("靴子", "Boots"), o = 2 }, ["10"] = { n = t("护腕", "Bracer"), o = 3 },
      ["20"] = { n = t("容器和箱子", "Bags"), o = 1 }, ["30"] = { n = t("药水", "Potions"), o = 1 }, ["40"] = { n = t("肉类", "Meat"), o = 1 },
    },
    folded = {},
    chars = {
      [me] = {
        ruleset = "RP", recipes = { [ALCH] = { 2330, 3170 } }, orders = orders,
        reviews = {}, reviewVotes = {},
        listing = { on = true, note = t("晚上 8 点后在线", "Online after 8 pm"), t = now - 7200, items = { [2330] = { own = 5000, full = 15000 } } },
      },
    },
    rulesets = {
      RP = {
        -- Auction House prices the player saw: just now, hours ago, days ago
        prices = {
          [11083] = { p = 1250, t = now - 600 }, [11084] = { p = 9800, t = now - 3 * 3600 },
          [11082] = { p = 3500, t = now - 2 * 86400 }, [249409] = { p = 120, t = now - 900 },
          [2589] = { p = 35, t = now - 300 }, [2320] = { p = 50, t = now - 300 },
        },
        crafters = {
          [ERIN] = crafter({ [3755] = TAIL, [3757] = TAIL }, "c1"),
          [MORTON] = crafter({ [1248805] = ENCH, [13644] = ENCH, [7418] = ENCH }, "c2"),
          [SONYA] = crafter({ [7418] = ENCH, [3755] = TAIL, [2538] = COOK }, "c3"),
        },
        listings = {
          [MORTON] = {
            t = now - 86400, note = t("附魔找我，主城常驻", "Enchants, always in the capital"), hash = "l1", got = now,
            items = { [1248805] = { own = 100000, full = 400000 }, [13644] = { full = 30000 }, [7418] = { own = 2000, full = 6000 } },
          },
          [KARL] = {
            t = now - 3 * 86400, note = t("便宜做包", "Cheap bags"), got = now, unverified = true, via = ERIN,
            items = { [3755] = { own = 2000 }, [3757] = { own = 5000, full = 20000 }, [1248805] = { own = 60000 } },
          },
          [SONYA] = {
            t = now - 86400, note = t("只接预约", "By appointment"), hash = "l2", got = now,
            items = { [1248805] = { own = 150000, full = 380000 }, [7418] = { full = 5000 } },
          },
        },
        reviews = {
          [ERIN] = {
            hash = "r1", t = now, votes = { [SONYA .. "|b0000001C"] = "+" },
            list = {
              e0000001C = { about = MORTON, role = "C", score = 5, text = t("速度快，材料一个没少", "Fast, and every reagent came back"), t = now - 5 * 86400, rid = 7418, result = "D" },
              e0000002C = { about = SONYA, role = "C", score = 5, text = t("做工好，准时", "Good work, on time"), t = now - 4 * 86400, rid = 1248805, result = "D" },
              e0000003C = { about = SONYA, role = "C", score = 5, text = "", t = now - 6 * 86400, rid = 7418, result = "D" },
            },
          },
          [SONYA] = {
            hash = "r2", t = now, votes = {},
            list = {
              b0000001C = { about = MORTON, role = "C", score = 3, text = t("约好的时间迟到了半小时", "Half an hour late for the meeting"), t = now - 2 * 86400, rid = 13644, result = "D" },
            },
          },
          [MORTON] = {
            hash = "r3", t = now, votes = {},
            list = {
              c0000001U = { about = me, role = "U", score = 5, text = t("爽快付款", "Paid at once"), t = now - 86400, rid = 13644, result = "D" },
              c0000002U = { about = ERIN, role = "U", score = 0, text = "", t = now - 3 * 86400, rid = 7418, result = "D" },
            },
          },
        },
      },
    },
  }
end

return {
  me = me, spells = spells, items = items, mats = mats, db = db,
  professionRecipe = 2330, professionCaption = t("炼金术（游戏自带的专业窗口，示意）", "Alchemy (the game's profession window, stand-in)"),
  guild = { { ERIN, true }, { SONYA, false } },
  online = { MORTON },
}
