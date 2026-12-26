package dev.crossswiftui.android

/*
 * JVM test of the actual host index, without an Android SDK or Compose runtime.
 * Run from the repository root with Kotlin 2.2 and JDK 17.
 *
 * d=$(mktemp -d)
 * src=Sources/CrossSwiftUI/Android/Kotlin/dev/crossswiftui/android/SwiftUIComposeHost.kt
 * sed -n '1p;/^internal class ControlChildOrders/,/^}/p' "$src" > "$d/ControlChildOrders.kt"
 * kotlinc -jvm-target 17 "$d/ControlChildOrders.kt" Tests/Android/ControlChildOrdersTest.kt -include-runtime -d "$d/test.jar"
 * java -Xms512m -Xmx512m -XX:+UseSerialGC -jar "$d/test.jar" --benchmark
 */

// Full-scan oracle used by the previous host. Check the assembled cache as
// well as the dirty set so invalidating an unrelated branch fails the test.
private fun scan(
    orders: Map<String, List<String>>,
    dirty: MutableSet<String>,
    assembled: MutableMap<String, *>,
) {
    do {
        var grew = false
        for ((key, children) in orders) {
            if (key in dirty) continue
            if (children.any { it in dirty }) {
                dirty.add(key)
                assembled.remove(key)
                grew = true
            }
        }
    } while (grew)
}

private fun verify() {
    val index = ControlChildOrders()
    val orders = HashMap<String, List<String>>()
    val keys = (0..18).map { it.toString() }

    fun order(parent: String, vararg children: String) {
        if (children.isEmpty()) orders.remove(parent) else orders[parent] = children.toList()
        index[parent] = children.toList()
    }

    fun checkChange(vararg keysChanged: String) {
        val changed = keysChanged.toMutableSet()
        val expected = changed.toMutableSet()
        val cached = keys.filterNot { it in changed }.associateWith { Any() }.toMutableMap()
        val retained = HashMap(cached)
        scan(orders, expected, retained)
        index.invalidateAncestors(changed, cached)
        check(changed == expected && cached == retained)
        for (key in keys) check(index[key] == orders[key])
    }

    order("0", "1", "2")
    order("1", "3", "3", "4")
    order("2", "5")
    checkChange("3")
    order("1", "4", "3", "3")
    checkChange("1")
    // The new parent may arrive before the old one loses the child.
    order("2", "3", "5")
    checkChange("3")
    order("1", "4")
    checkChange("3", "5")
    orders.remove("2")
    index.remove("2")
    checkChange("2")
    checkChange("3")
    order("0")
    checkChange("1")
    order("6", "7")
    order("7", "6")
    checkChange("6") // Cyclic input must terminate in the invalidator.
    orders.clear()
    index.clear()
    checkChange("7")
    order("0", "7")
    checkChange("7")

    val random = kotlin.random.Random(134)
    repeat(5000) {
        val key = keys.random(random)
        when (random.nextInt(100)) {
            0 -> { orders.clear(); index.clear() }
            in 1..20 -> { orders.remove(key); index.remove(key) }
            else -> order(key, *Array(random.nextInt(6)) { keys.random(random) })
        }
        checkChange(key, keys.random(random))
        checkChange(keys.random(random))
    }
}

private fun benchmark() {
    for (size in listOf(100, 1000, 10000)) {
        val keys = Array(size) { "key$it" }
        val orders = HashMap<String, List<String>>()
        val index = ControlChildOrders()
        for ((key, list) in (1 until size).groupBy({ keys[(it - 1) / 8] }, { keys[it] })) {
            orders[key] = list
            index[key] = list
        }
        for (indexed in listOf(false, true)) {
            val times = LongArray(1000)
            val cache = orders.keys.associateWith { it }.toMutableMap()
            repeat(times.size + 1200) { step ->
                val dirty = hashSetOf(keys[size / 2 + (step * 127) % (size / 2)])
                val start = System.nanoTime()
                if (indexed) index.invalidateAncestors(dirty, cache) else scan(orders, dirty, cache)
                val elapsed = System.nanoTime() - start
                check(keys[0] !in cache)
                for (key in dirty) if (key in orders) cache[key] = key
                if (step >= 1200) times[step - 1200] = elapsed
            }
            times.sort()
            println("nodes=$size indexed=$indexed samples=${times.size} mean_ns=${times.average()} " +
                "p50_ns=${times[499]} p95_ns=${times[949]} p99_ns=${times[989]} max_ns=${times.last()}")
        }
    }
}

fun main(args: Array<String>) {
    verify()
    println("ControlChildOrders checks passed")
    if ("--benchmark" in args) benchmark()
}
