package app.sapoche.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** The cases are shared with Swift and Dart (`together_vectors.json`): the three must tell the same room and the same people. */
class TogetherTest {
    private val vectors = Json.parseToJsonElement(checkNotNull(javaClass.getResource("/together_vectors.json")).readText()).jsonObject

    private fun JsonObject.text(key: String): String? = getValue(key).let { if (it is JsonNull) null else it.jsonPrimitive.content }

    private fun members(of: JsonObject) = of.getValue("members").jsonArray.map { it.jsonObject }.map {
        Member(
            id = it.text("id")!!,
            name = it.text("name")!!,
            ready = true,
            solo = it["solo"]?.jsonPrimitive?.booleanOrNull ?: false,
            away = it["away"]?.jsonPrimitive?.booleanOrNull ?: false,
        )
    }

    @Test
    fun `a room code gives the same key as on the other sides, and not itself`() {
        for (case in vectors.getValue("keys").jsonArray.map { it.jsonObject }) {
            val code = case.text("code")!!
            assertEquals(case.text("key"), Together.roomKey(code), code)
            assertNotEquals(code, Together.roomKey(code))
            assertEquals(16, Together.roomKey(code).length)
        }
    }

    @Test
    fun `every case of who listens along comes out the same`() {
        for (case in vectors.getValue("here").jsonArray.map { it.jsonObject }) {
            val name = case.text("name")
            val got = Together.here(case.text("code")!!, case.text("roomName"), case.text("you"), case.getValue("solo").jsonPrimitive.boolean, members(case))
            val expect = case.getValue("expect").jsonObject
            assertEquals(expect.text("key"), got.key, name)
            assertEquals(expect.text("roomName"), got.roomName, name)
            assertEquals(
                expect.getValue("others").jsonArray.map { (it as JsonArray).let { p -> p[0].jsonPrimitive.content to p[1].jsonPrimitive.content } },
                got.others.map { it.id to it.name },
                name,
            )
        }
    }

    @Test
    fun `every case of who put a song on comes out the same`() {
        for (case in vectors.getValue("adder").jsonArray.map { it.jsonObject }) {
            val name = case.text("name")
            val got = Together.adder(case.text("addedBy")!!, case.getValue("auto").jsonPrimitive.boolean, case.text("you"), members(case))
            val expect = case.getValue("expect")
            if (expect is JsonNull) {
                assertNull(got, name)
            } else {
                assertEquals(expect.jsonArray[0].jsonPrimitive.content to expect.jsonArray[1].jsonPrimitive.content, got?.let { it.id to it.name }, name)
            }
        }
    }
}
