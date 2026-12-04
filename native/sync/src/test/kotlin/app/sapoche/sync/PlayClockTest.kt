package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long

/** The cases are shared with Swift and Dart (`recap_vectors.json`): the three must count the same time the same way. */
class PlayClockTest {
    private val vectors = Json.parseToJsonElement(checkNotNull(javaClass.getResource("/recap_vectors.json")).readText()).jsonObject
    private val base = vectors.getValue("base").jsonPrimitive.long

    @Test
    fun `every case of the vectors comes out the same`() {
        for (case in vectors.getValue("clock").jsonArray.map { it.jsonObject }) {
            val name = case.getValue("name").jsonPrimitive.content
            val got = mutableListOf<List<Any?>>()
            val logged = mutableListOf<String>()
            var wallNow = base
            var room = false
            val clock = PlayClock(wall = { wallNow }, room = { room }, log = { logged += it }) { id, endAt, ms, inRoom ->
                got += listOf(id, endAt - base, ms, inRoom)
            }
            for (event in case.getValue("events").jsonArray.map { it.jsonObject }) {
                val t = event.getValue("t").jsonPrimitive.long
                wallNow = base + t
                when (event.getValue("op").jsonPrimitive.content) {
                    "begin" -> clock.begin(event.getValue("id").let { if (it is JsonNull) null else it.jsonPrimitive.content }, t)
                    "play" -> clock.setPlaying(true, t)
                    "pause" -> clock.setPlaying(false, t)
                    "checkpoint" -> clock.checkpoint(t)
                    "room" -> room = event.getValue("on").jsonPrimitive.boolean
                }
            }
            val want = case.getValue("commits").jsonArray.map {
                val row = it.jsonArray
                listOf<Any?>(row[0].jsonPrimitive.content, row[1].jsonPrimitive.long, row[2].jsonPrimitive.long, row[3].jsonPrimitive.boolean)
            }
            assertEquals(want, got, name)
            assertEquals(case.getValue("log").jsonArray.map { it.jsonPrimitive.content }, logged, name)
        }
    }

    @Test
    fun `a checkpoint is due a minute after the stretch began and not while nothing plays`() {
        val clock = PlayClock(wall = { 0 }) { _, _, _, _ -> }
        assertNull(clock.msUntilCheckpoint(0))
        clock.begin("a", 0)
        assertNull(clock.msUntilCheckpoint(0))
        clock.setPlaying(true, 1_000)
        assertEquals(60_000L, clock.msUntilCheckpoint(1_000))
        assertEquals(10_000L, clock.msUntilCheckpoint(51_000))
        assertEquals(0L, clock.msUntilCheckpoint(100_000))
        clock.setPlaying(false, 20_000)
        assertNull(clock.msUntilCheckpoint(20_000))
    }

    @Test
    fun `a stretch is cut where the local hour changes`() {
        for (case in vectors.getValue("slices").jsonArray.map { it.jsonObject }) {
            val offset = case.getValue("offsetMin").jsonPrimitive.long * 60_000
            val got = RecapDays.slices(case.getValue("endAt").jsonPrimitive.long, case.getValue("ms").jsonPrimitive.long) { offset }
            val want = case.getValue("slices").jsonArray.map {
                val row = it.jsonArray
                RecapDays.Slice(row[0].jsonPrimitive.content, row[1].jsonPrimitive.content.toInt(), row[2].jsonPrimitive.long)
            }
            assertEquals(want, got, case.getValue("name").jsonPrimitive.content)
        }
    }

    @Test
    fun `the day is the day on the wall of the person`() {
        for (case in vectors.getValue("days").jsonArray.map { it.jsonObject }) {
            val at = case.getValue("at").jsonPrimitive.long
            val offset = case.getValue("offsetMin").jsonPrimitive.long * 60_000
            assertEquals(case.getValue("day").jsonPrimitive.content, RecapDays.dayOf(at, offset))
        }
    }

    @Test
    fun `a stretch of no length has no slices`() {
        assertEquals(emptyList(), RecapDays.slices(1_000, 0) { 0 })
    }
}
