//! kitchen-notes: a family's recipes in Markdown, with a history long enough to search, tags,
//! one of them on the wrong commit, and two stashes.

const std = @import("std");
const main = @import("main.zig");
const Repo = main.Repo;
const Person = main.Person;

pub const sample: main.Sample = .{
    .name = "kitchen-notes",
    .tasks = @embedFile("tasks/kitchen-notes.md"),
    .build = build,
    .checks = .{
        .{ .label = "the stash of the shopping list is gone", .holds = shoppingDropped },
        .{ .label = "the summer party menu is out of the history and waits in the files", .holds = menuUncommitted },
        .{ .label = "the fan oven temperatures are committed alone, their stash gone", .holds = ovenCommitted },
        .{ .label = "the cardamom buns are back as they last were, in a commit of their own", .holds = bunsBack },
        .{ .label = "v1.0 tags the commit that added the index", .holds = tagMoved },
    },
};

const menu_subject = "Draft the menu for the summer party";
const index_subject = "Add an index of all recipes";
const shopping_stash = "shopping list for the market";
const oven_stash = "oven temperatures for fan ovens";

fn build(r: *Repo) !void {
    _ = try r.git(&.{ "init", "--quiet" });
    const day = 24 * 60;
    try r.commitFiles(Person.mara, 0, "Start a collection of the family's recipes", &.{
        .{ .path = "README.md", .data = readme },
        .{ .path = "recipes/pancakes.md", .data = pancakes },
    });
    try r.commitFiles(Person.tomas, day, "Add grandmother's lentil soup", &.{
        .{ .path = "recipes/lentil-soup.md", .data = lentil_soup_salty },
    });
    try r.commitFiles(Person.priya, 2 * day, "Add dal tadka", &.{
        .{ .path = "recipes/dal-tadka.md", .data = dal_tadka },
    });
    try r.commitFiles(Person.mara, day + 300, "Add cardamom buns", &.{
        .{ .path = "recipes/cardamom-buns.md", .data = cardamom_buns_first },
    });
    try r.commitFiles(Person.aiko, 3 * day, "Add miso glazed aubergine", &.{
        .{ .path = "recipes/miso-aubergine.md", .data = miso_aubergine },
    });
    try r.commitFiles(Person.lukas, day, "Add potato salad from the Palatinate", &.{
        .{ .path = "recipes/potato-salad.md", .data = potato_salad },
    });
    _ = try r.git(&.{ "tag", "v0.9" });
    try r.commitFiles(Person.tomas, 2 * day, "Use less salt in the lentil soup", &.{
        .{ .path = "recipes/lentil-soup.md", .data = lentil_soup },
    });
    try r.commitFiles(Person.mara, day, index_subject, &.{
        .{ .path = "index.md", .data = index_first },
    });
    try r.commitFiles(Person.priya, 4 * day, "Add chana masala", &.{
        .{ .path = "recipes/chana-masala.md", .data = chana_masala },
    });
    try r.commitFiles(Person.mara, day, "Bake the cardamom buns longer", &.{
        .{ .path = "recipes/cardamom-buns.md", .data = cardamom_buns },
    });
    try r.commitFiles(Person.aiko, 2 * day, "Add onigiri", &.{
        .{ .path = "recipes/onigiri.md", .data = onigiri_first },
    });
    try r.commitFiles(Person.lukas, 3 * day, "Add plum cake", &.{
        .{ .path = "recipes/plum-cake.md", .data = plum_cake },
    });
    try r.as(Person.mara, 90);
    _ = try r.git(&.{ "tag", "--annotate", "v1.0", "--message", "The first collection, for the family's reunion" });
    try r.commitFiles(Person.tomas, 5 * day, "Keep a shopping list for the weekly market", &.{
        .{ .path = "shopping.md", .data = shopping },
    });
    try r.as(Person.mara, 2 * day);
    _ = try r.git(&.{ "rm", "--quiet", "recipes/cardamom-buns.md" });
    try r.commitFiles(Person.mara, 0, "Remove a recipe nobody bakes", &.{
        .{ .path = "index.md", .data = index_without_buns },
    });
    try r.commitFiles(Person.priya, day, "Add mango lassi", &.{
        .{ .path = "recipes/mango-lassi.md", .data = mango_lassi },
    });
    try r.commitFiles(Person.aiko, 3 * day, "Weigh the rice for onigiri", &.{
        .{ .path = "recipes/onigiri.md", .data = onigiri },
    });
    try r.commitFiles(Person.lukas, day, "List the new recipes in the index", &.{
        .{ .path = "index.md", .data = index_last },
    });
    try r.commitFiles(Person.mara, 2 * day, menu_subject, &.{
        .{ .path = "menus/summer-party.md", .data = summer_party },
    });

    try r.as(Person.mara, 3 * 60);
    try r.write("shopping.md", shopping_market);
    _ = try r.git(&.{ "stash", "push", "--quiet", "--message", shopping_stash });
    try r.as(Person.mara, 2 * 60);
    try r.write("recipes/plum-cake.md", plum_cake_fan);
    try r.write("recipes/miso-aubergine.md", miso_aubergine_fan);
    _ = try r.git(&.{ "stash", "push", "--quiet", "--message", oven_stash });
}

fn stashes(r: *Repo) ![]const u8 {
    return r.git(&.{ "stash", "list", "--format=%s" });
}

fn shoppingDropped(r: *Repo) !bool {
    return !main.contains(try stashes(r), shopping_stash);
}

fn menuUncommitted(r: *Repo) !bool {
    if (try r.findCommit("HEAD", menu_subject) != null) return false;
    if (try r.fileAt("HEAD", "menus/summer-party.md") != null) return false;
    const menu = try r.read("menus/summer-party.md") orelse return false;
    return std.mem.eql(u8, menu, summer_party);
}

fn ovenCommitted(r: *Repo) !bool {
    if (main.contains(try stashes(r), oven_stash)) return false;
    for (try r.commits("HEAD")) |commit| {
        if (!try r.changedOnly(commit, &.{ "recipes/plum-cake.md", "recipes/miso-aubergine.md" })) continue;
        const cake = try r.fileAt(commit, "recipes/plum-cake.md") orelse continue;
        if (std.mem.eql(u8, cake, plum_cake_fan)) return true;
    }
    return false;
}

fn bunsBack(r: *Repo) !bool {
    const buns = try r.fileAt("HEAD", "recipes/cardamom-buns.md") orelse return false;
    if (!std.mem.eql(u8, buns, cardamom_buns)) return false;
    // The commit that brought them back, the last that added them, changed them and the index
    // at most.
    const added = try r.git(&.{
        "log", "-1", "--format=%H", "--diff-filter=A", "HEAD", "--", "recipes/cardamom-buns.md",
    });
    return try r.changedOnly(added, &.{"recipes/cardamom-buns.md"}) or
        try r.changedOnly(added, &.{ "recipes/cardamom-buns.md", "index.md" });
}

fn tagMoved(r: *Repo) !bool {
    const tagged = try r.commitOf("refs/tags/v1.0") orelse return false;
    const index = try r.findCommit("--all", index_subject) orelse return false;
    return std.mem.eql(u8, tagged, index);
}

const readme =
    \\# Kitchen notes
    \\
    \\The recipes our family cooks again and again, written down before they are forgotten.
    \\Each recipe is a file of its own in `recipes/`, and `index.md` lists them all.
    \\
    \\Quantities are for four people unless a recipe says otherwise. Oven temperatures are for a
    \\conventional oven, top and bottom heat.
    \\
;

const pancakes =
    \\# Pancakes
    \\
    \\Makes about twelve.
    \\
    \\- 250 g flour
    \\- 2 eggs
    \\- 400 ml milk
    \\- 1 pinch of salt
    \\- butter for the pan
    \\
    \\1. Whisk the flour, eggs, milk and salt into a smooth batter. Let it rest for 20 minutes.
    \\2. Melt a little butter in a pan over medium heat.
    \\3. Pour in a ladle of batter, tilt the pan to spread it, and turn the pancake once the
    \\   edges are golden.
    \\
;

const lentil_soup_salty =
    \\# Grandmother's lentil soup
    \\
    \\- 300 g brown lentils
    \\- 1 onion, 2 carrots, 1 leek, diced
    \\- 2 potatoes, diced
    \\- 1.5 l vegetable stock
    \\- 2 tsp salt
    \\- 2 tbsp vinegar
    \\- 4 smoked sausages
    \\
    \\1. Soften the onion in a little oil, then add the carrots and the leek.
    \\2. Add the lentils, potatoes, stock and salt, and simmer for 40 minutes.
    \\3. Warm the sausages in the soup for the last 10 minutes.
    \\4. Season with vinegar just before serving.
    \\
;

const lentil_soup =
    \\# Grandmother's lentil soup
    \\
    \\- 300 g brown lentils
    \\- 1 onion, 2 carrots, 1 leek, diced
    \\- 2 potatoes, diced
    \\- 1.5 l vegetable stock
    \\- 1 tsp salt, more to taste: the stock and the sausages are salty already
    \\- 2 tbsp vinegar
    \\- 4 smoked sausages
    \\
    \\1. Soften the onion in a little oil, then add the carrots and the leek.
    \\2. Add the lentils, potatoes, stock and salt, and simmer for 40 minutes.
    \\3. Warm the sausages in the soup for the last 10 minutes.
    \\4. Season with vinegar just before serving.
    \\
;

const dal_tadka =
    \\# Dal tadka
    \\
    \\- 250 g yellow split lentils (toor dal)
    \\- 1 tsp turmeric
    \\- 1 tsp salt
    \\- For the tadka: 2 tbsp ghee, 1 tsp cumin seeds, 2 dried chillies, 3 cloves of garlic,
    \\  1 onion, 2 tomatoes
    \\
    \\1. Rinse the lentils and cook them in 800 ml water with turmeric and salt until soft,
    \\   about 30 minutes.
    \\2. Heat the ghee, fry the cumin and chillies until they crackle, then the garlic and
    \\   onion until golden, then the tomatoes until they fall apart.
    \\3. Pour the tadka over the lentils and serve with rice.
    \\
;

const cardamom_buns_first =
    \\# Cardamom buns
    \\
    \\Makes sixteen.
    \\
    \\- 500 g flour
    \\- 250 ml milk, warm
    \\- 75 g butter, soft
    \\- 75 g sugar
    \\- 1 packet of dry yeast
    \\- 2 tsp ground cardamom
    \\- For the filling: 100 g butter, 80 g brown sugar, 2 tsp cardamom
    \\
    \\1. Knead the dough and let it rise for an hour.
    \\2. Roll it out, spread the filling, fold it in three and cut it into strips.
    \\3. Twist each strip into a knot and let the buns rise for 30 minutes.
    \\4. Bake at 200 °C for 10 minutes.
    \\
;

const cardamom_buns =
    \\# Cardamom buns
    \\
    \\Makes sixteen.
    \\
    \\- 500 g flour
    \\- 250 ml milk, warm
    \\- 75 g butter, soft
    \\- 75 g sugar
    \\- 1 packet of dry yeast
    \\- 2 tsp ground cardamom
    \\- For the filling: 100 g butter, 80 g brown sugar, 2 tsp cardamom
    \\
    \\1. Knead the dough and let it rise for an hour.
    \\2. Roll it out, spread the filling, fold it in three and cut it into strips.
    \\3. Twist each strip into a knot and let the buns rise for 30 minutes.
    \\4. Brush them with beaten egg and bake at 200 °C for 12 to 14 minutes, until deep golden.
    \\
;

const miso_aubergine =
    \\# Miso glazed aubergine
    \\
    \\- 2 aubergines, halved lengthwise
    \\- 3 tbsp white miso
    \\- 1 tbsp mirin
    \\- 1 tbsp sugar
    \\- 1 tsp sesame oil
    \\- sesame seeds and spring onion to serve
    \\
    \\1. Score the cut sides in a diamond pattern and brush them with oil.
    \\2. Roast cut side down at 200 °C for 20 minutes.
    \\3. Stir miso, mirin, sugar and sesame oil together, spread it over the cut sides, and
    \\   grill for 3 minutes until it bubbles.
    \\
;

const miso_aubergine_fan =
    \\# Miso glazed aubergine
    \\
    \\- 2 aubergines, halved lengthwise
    \\- 3 tbsp white miso
    \\- 1 tbsp mirin
    \\- 1 tbsp sugar
    \\- 1 tsp sesame oil
    \\- sesame seeds and spring onion to serve
    \\
    \\1. Score the cut sides in a diamond pattern and brush them with oil.
    \\2. Roast cut side down at 200 °C (180 °C fan) for 20 minutes.
    \\3. Stir miso, mirin, sugar and sesame oil together, spread it over the cut sides, and
    \\   grill for 3 minutes until it bubbles.
    \\
;

const potato_salad =
    \\# Potato salad from the Palatinate
    \\
    \\- 1 kg waxy potatoes
    \\- 1 onion, finely chopped
    \\- 250 ml hot beef stock
    \\- 4 tbsp white wine vinegar
    \\- 4 tbsp sunflower oil
    \\- 1 tsp mustard, salt, pepper
    \\- chives
    \\
    \\1. Boil the potatoes in their skins, peel them while warm and slice them.
    \\2. Bring the stock to the boil with the onion, vinegar and mustard, and pour it over the
    \\   potatoes.
    \\3. Let them soak it up for an hour, then stir in the oil, season, and add the chives.
    \\
;

const chana_masala =
    \\# Chana masala
    \\
    \\- 2 tins of chickpeas, drained
    \\- 2 onions, 4 cloves of garlic, a thumb of ginger
    \\- 1 tin of chopped tomatoes
    \\- 2 tsp garam masala, 1 tsp cumin, 1 tsp coriander, 1/2 tsp chilli
    \\- lemon juice, fresh coriander
    \\
    \\1. Fry the onions slowly until dark golden, about 15 minutes.
    \\2. Add garlic, ginger and the spices, and fry for a minute.
    \\3. Add the tomatoes and chickpeas, and simmer for 20 minutes.
    \\4. Finish with lemon juice and coriander.
    \\
;

const onigiri_first =
    \\# Onigiri
    \\
    \\Makes eight.
    \\
    \\- 2 cups of Japanese short-grain rice
    \\- salt
    \\- fillings: salmon flakes, umeboshi, tuna with mayonnaise
    \\- nori, cut into strips
    \\
    \\1. Cook the rice and let it cool until it can be handled.
    \\2. Wet your hands, rub them with salt, and shape a handful of rice around a spoon of
    \\   filling into a triangle.
    \\3. Wrap a strip of nori around the bottom.
    \\
;

const onigiri =
    \\# Onigiri
    \\
    \\Makes eight.
    \\
    \\- 360 g Japanese short-grain rice, cooked in 430 ml water
    \\- salt
    \\- fillings: salmon flakes, umeboshi, tuna with mayonnaise
    \\- nori, cut into strips
    \\
    \\1. Cook the rice and let it cool until it can be handled.
    \\2. Wet your hands, rub them with salt, and shape a handful of rice around a spoon of
    \\   filling into a triangle.
    \\3. Wrap a strip of nori around the bottom.
    \\
;

const plum_cake =
    \\# Plum cake
    \\
    \\For a baking tray.
    \\
    \\- 400 g flour, 1 packet of dry yeast, 200 ml warm milk, 50 g sugar, 60 g butter, 1 egg
    \\- 2 kg plums, stoned and quartered
    \\- For the crumble: 150 g flour, 100 g sugar, 100 g butter, 1 tsp cinnamon
    \\
    \\1. Knead a yeast dough and let it rise for 45 minutes.
    \\2. Roll it out on the tray and cover it with the plums, standing close together.
    \\3. Rub the crumble together and scatter it over the plums.
    \\4. Bake at 180 °C for 40 minutes. Serve with whipped cream.
    \\
;

const plum_cake_fan =
    \\# Plum cake
    \\
    \\For a baking tray.
    \\
    \\- 400 g flour, 1 packet of dry yeast, 200 ml warm milk, 50 g sugar, 60 g butter, 1 egg
    \\- 2 kg plums, stoned and quartered
    \\- For the crumble: 150 g flour, 100 g sugar, 100 g butter, 1 tsp cinnamon
    \\
    \\1. Knead a yeast dough and let it rise for 45 minutes.
    \\2. Roll it out on the tray and cover it with the plums, standing close together.
    \\3. Rub the crumble together and scatter it over the plums.
    \\4. Bake at 180 °C (160 °C fan) for 40 minutes. Serve with whipped cream.
    \\
;

const mango_lassi =
    \\# Mango lassi
    \\
    \\- 2 ripe mangoes, or 400 g mango pulp
    \\- 500 g plain yoghurt
    \\- 200 ml cold milk
    \\- 2 tbsp sugar, a pinch of ground cardamom
    \\
    \\Blend everything until smooth, and serve it cold.
    \\
;

const shopping =
    \\# Shopping list
    \\
    \\For the market on Saturday morning.
    \\
    \\- eggs
    \\- milk
    \\- potatoes
    \\
;

const shopping_market =
    \\# Shopping list
    \\
    \\For the market on Saturday morning.
    \\
    \\- eggs
    \\- milk
    \\- potatoes
    \\- plums, 2 kg, if they still have them
    \\- fresh coriander
    \\- a smoked sausage for each of us
    \\
;

const index_first =
    \\# Index
    \\
    \\## Soups and mains
    \\
    \\- [Grandmother's lentil soup](recipes/lentil-soup.md)
    \\- [Dal tadka](recipes/dal-tadka.md)
    \\- [Miso glazed aubergine](recipes/miso-aubergine.md)
    \\- [Potato salad from the Palatinate](recipes/potato-salad.md)
    \\
    \\## Baking and sweets
    \\
    \\- [Pancakes](recipes/pancakes.md)
    \\- [Cardamom buns](recipes/cardamom-buns.md)
    \\
;

const index_without_buns =
    \\# Index
    \\
    \\## Soups and mains
    \\
    \\- [Grandmother's lentil soup](recipes/lentil-soup.md)
    \\- [Dal tadka](recipes/dal-tadka.md)
    \\- [Miso glazed aubergine](recipes/miso-aubergine.md)
    \\- [Potato salad from the Palatinate](recipes/potato-salad.md)
    \\
    \\## Baking and sweets
    \\
    \\- [Pancakes](recipes/pancakes.md)
    \\
;

const index_last =
    \\# Index
    \\
    \\## Soups and mains
    \\
    \\- [Grandmother's lentil soup](recipes/lentil-soup.md)
    \\- [Dal tadka](recipes/dal-tadka.md)
    \\- [Chana masala](recipes/chana-masala.md)
    \\- [Miso glazed aubergine](recipes/miso-aubergine.md)
    \\- [Onigiri](recipes/onigiri.md)
    \\- [Potato salad from the Palatinate](recipes/potato-salad.md)
    \\
    \\## Baking and sweets
    \\
    \\- [Pancakes](recipes/pancakes.md)
    \\- [Plum cake](recipes/plum-cake.md)
    \\
    \\## Drinks
    \\
    \\- [Mango lassi](recipes/mango-lassi.md)
    \\
;

const summer_party =
    \\# Summer party, 18 July
    \\
    \\About thirty people, in the garden. To be confirmed with everyone.
    \\
    \\- Potato salad from the Palatinate, a double batch
    \\- Miso glazed aubergine on the grill
    \\- Onigiri for the children
    \\- Plum cake, two trays
    \\- Mango lassi
    \\
;
