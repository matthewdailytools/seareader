package com.matthewdailytools.seareader

import android.content.SharedPreferences
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs

internal class ReadingGoals(private val settings: SharedPreferences) {
    data class Day(val date: LocalDate, val millis: Long, val targetMinutes: Int)
    data class Settings(val daily: Int?, val annual: Int?, val enabled: Boolean?, val countPdf: Boolean?)

    var daily: Int
        get() = settings.getInt("daily", 20)
        @Synchronized set(value) {
            require(value in 1..1440)
            val edit = settings.edit().putInt("daily", value)
            val day = LocalDate.now()
            if (settings.contains("time_$day")) edit.putInt("target_$day", value)
            edit.apply()
        }
    var annual: Int
        get() = settings.getInt("annual", 12)
        @Synchronized set(value) { require(value in 1..9999); settings.edit().putInt("annual", value).apply() }
    var enabled: Boolean
        get() = settings.getBoolean("enabled", true)
        @Synchronized set(value) { settings.edit().putBoolean("enabled", value).apply() }
    var countPdf: Boolean
        get() = settings.getBoolean("countPdf", true)
        @Synchronized set(value) { settings.edit().putBoolean("countPdf", value).apply() }

    init {
        // Earlier Android builds saved time without saving the day's target.
        val stored = settings.all
        val legacyDays = stored.keys.filter { it.startsWith("time_") && "target_${it.removePrefix("time_")}" !in stored }
        if (legacyDays.isNotEmpty()) {
            val edit = settings.edit()
            for (key in legacyDays) edit.putInt("target_${key.removePrefix("time_")}", daily)
            edit.apply()
        }
    }

    fun elapsed(day: LocalDate = LocalDate.now()) = settings.getLong("time_$day", 0)

    fun target(day: LocalDate) = settings.getInt("target_$day", daily)

    @Synchronized fun record(samples: List<ReadingTimeSampler.Sample>) {
        if (samples.isEmpty()) return
        val edit = settings.edit()
        samples.groupBy { it.day }.forEach { (day, values) ->
            val previous = elapsed(day)
            edit.putLong("time_$day", maxOf(previous, (previous + values.sumOf { it.millis }).coerceAtMost(86_400_000)))
            if (!settings.contains("target_$day")) edit.putInt("target_$day", daily)
        }
        edit.apply()
    }

    @Synchronized fun exchangeSnapshot(): Pair<List<Day>, Settings> {
        val days = settings.all.keys.mapNotNull { key ->
            if (!key.startsWith("time_")) return@mapNotNull null
            val date = runCatching { LocalDate.parse(key.removePrefix("time_")) }.getOrNull() ?: return@mapNotNull null
            Day(date, elapsed(date), target(date))
        }.sortedBy { it.date }
        return days to Settings(daily, annual, enabled, countPdf)
    }

    @Synchronized fun applyExchange(days: List<Day>, incoming: Settings?) {
        val edit = settings.edit()
        for (day in days) {
            if (!settings.contains("time_${day.date}")) {
                edit.putLong("time_${day.date}", day.millis)
                edit.putInt("target_${day.date}", day.targetMinutes)
            }
        }
        if (incoming != null) {
            if (!settings.contains("daily")) incoming.daily?.let { edit.putInt("daily", it) }
            if (!settings.contains("annual")) incoming.annual?.let { edit.putInt("annual", it) }
            if (!settings.contains("enabled")) incoming.enabled?.let { edit.putBoolean("enabled", it) }
            if (!settings.contains("countPdf")) incoming.countPdf?.let { edit.putBoolean("countPdf", it) }
        }
        edit.apply()
    }

    fun completed(books: List<Book>, year: Int = LocalDate.now().year, zone: ZoneId = ZoneId.systemDefault()): Int =
        completedBooks(books, year, zone).size

    fun completedBooks(books: List<Book>, year: Int = LocalDate.now().year, zone: ZoneId = ZoneId.systemDefault()): List<Book> =
        books.filter { it.finished?.let { time -> Instant.ofEpochMilli(time).atZone(zone).year == year } == true }
}

internal class ReadingTimeSampler {
    data class Sample(val day: LocalDate, val millis: Long)
    private data class Tick(val uptime: Long, val wall: ZonedDateTime)
    private var last: Tick? = null
    private var activity: Long? = null

    fun interaction(uptime: Long, wall: ZonedDateTime): List<Sample> {
        val previous = activity ?: return emptyList()
        val result = if (uptime - previous >= 300_000) sample(true, uptime, wall) else emptyList()
        activity = uptime
        return result
    }

    fun sample(active: Boolean, uptime: Long, wall: ZonedDateTime): List<Sample> {
        val prior = last
        val interaction = activity
        last = if (active) Tick(uptime, wall) else null
        activity = if (active) (interaction ?: uptime) else null
        if (prior == null || interaction == null) return emptyList()
        val elapsed = uptime - prior.uptime
        val real = wall.toInstant().toEpochMilli() - prior.wall.toInstant().toEpochMilli()
        val duration = minOf(elapsed, 300_000 - (prior.uptime - interaction))
        if (elapsed !in 1..15_500 || abs(elapsed - real) > 2000 || duration <= 0) return emptyList()
        val day = prior.wall.toLocalDate()
        val midnight = day.plusDays(1).atStartOfDay(prior.wall.zone).toInstant().toEpochMilli()
        val before = minOf(duration, midnight - prior.wall.toInstant().toEpochMilli()).coerceAtLeast(0)
        return buildList {
            if (before > 0) add(Sample(day, before))
            if (duration > before) add(Sample(day.plusDays(1), duration - before))
        }
    }
}
