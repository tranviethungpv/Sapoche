package app.sapoche.sync

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ClockSyncTest {

    @Test
    fun `no samples means no sync and zero offset`() {
        val clock = ClockSync()
        assertFalse(clock.hasSync())
        assertEquals(0.0, clock.offsetMs())
        assertNull(clock.bestRttMs())
    }

    @Test
    fun `offset is server time minus the local midpoint of the exchange`() {
        val clock = ClockSync()
        // Sent at local 1000, answered at 1040, server read 6020: midpoint 1020, so offset 5000
        clock.addSample(c0 = 1000, c2 = 1040, s1 = 6020)
        assertEquals(5000.0, clock.offsetMs())
        assertEquals(40.0, clock.bestRttMs())
        assertEquals(6500L, clock.toServer(1500))
        assertEquals(1500L, clock.toLocal(6500))
    }

    @Test
    fun `the lowest latency sample wins`() {
        val clock = ClockSync()
        clock.addSample(0, 400, 5000 + 200 + 90)   // slow and lopsided: offset estimate 5090
        clock.addSample(1000, 1020, 6010)          // fast: offset 5000
        clock.addSample(2000, 2300, 7100)          // slow again
        assertEquals(5000.0, clock.offsetMs())
        assertEquals(20.0, clock.bestRttMs())
    }

    @Test
    fun `a fast sample from minutes ago gives way to a fresh one, since the clocks drift apart meanwhile`() {
        val clock = ClockSync()
        clock.addSample(c0 = 1_000, c2 = 1_010, s1 = 6_005)             // rtt 10, offset 5000
        clock.addSample(c0 = 300_980, c2 = 301_010, s1 = 306_025)       // five minutes later: rtt 30, offset 5030
        assertEquals(5030.0, clock.offsetMs(), "after five minutes the old sample may be 30 ms off")
        assertEquals(30.0, clock.bestRttMs())
    }

    @Test
    fun `a fresh sample with a slow round trip does not beat a fast one from seconds ago`() {
        val clock = ClockSync()
        clock.addSample(c0 = 0, c2 = 10, s1 = 5_005)                    // rtt 10, offset 5000
        clock.addSample(c0 = 9_700, c2 = 10_000, s1 = 15_000)           // ten seconds later: rtt 300, offset 5150
        assertEquals(5000.0, clock.offsetMs())
    }

    @Test
    fun `old samples fall out of the window`() {
        val clock = ClockSync(windowSize = 3)
        clock.addSample(0, 10, 5005)       // rtt 10, offset 5000
        repeat(3) { clock.addSample(100L * it, 100L * it + 50, 9000) } // rtt 50 each
        assertEquals(50.0, clock.bestRttMs(), "the very fast sample must have expired")
    }

    @Test
    fun `negative round trips are discarded`() {
        val clock = ClockSync()
        clock.addSample(c0 = 1000, c2 = 900, s1 = 5000)
        assertFalse(clock.hasSync())
    }
}

class DriftControllerTest {

    @Test
    fun `inside the deadband nothing happens`() {
        val c = DriftController()
        assertEquals(DriftAction.None, c.decide(0))
        assertEquals(DriftAction.None, c.decide(39))
        assertEquals(DriftAction.None, c.decide(-40))
    }

    @Test
    fun `ahead means slow down and behind means speed up`() {
        assertEquals(DriftAction.SetSpeed(0.97f), DriftController().decide(100))
        assertEquals(DriftAction.SetSpeed(1.03f), DriftController().decide(-100))
    }

    @Test
    fun `beyond the seek threshold it seeks`() {
        assertEquals(DriftAction.Seek, DriftController().decide(401))
        assertEquals(DriftAction.Seek, DriftController().decide(-2000))
    }

    @Test
    fun `speed change holds until nearly aligned then restores`() {
        val c = DriftController()
        assertEquals(DriftAction.SetSpeed(0.97f), c.decide(100))
        assertEquals(DriftAction.None, c.decide(60))   // still correcting, no repeat
        assertEquals(DriftAction.None, c.decide(20))   // above the settle threshold
        assertEquals(DriftAction.SetSpeed(1f), c.decide(10))
        assertEquals(DriftAction.None, c.decide(10))   // back in the deadband
    }

    @Test
    fun `overshooting restores normal speed at once`() {
        val c = DriftController()
        c.decide(100)
        assertEquals(DriftAction.SetSpeed(1f), c.decide(-30))
    }

    @Test
    fun `hysteresis - a drift of 30ms does not restart correction after settling`() {
        val c = DriftController()
        c.decide(100)
        c.decide(5) // settled
        assertEquals(DriftAction.None, c.decide(30))
    }
}

class ProtocolTest {

    @Test
    fun `parses an advance message`() {
        val msg = Protocol.parse("""{"t":"advance","epoch":7,"index":2,"startedAt":1790660600123}""")
        assertIs<ServerMessage.Advance>(msg)
        assertEquals(7L, msg.epoch)
        assertEquals(2, msg.index)
        assertEquals(1790660600123L, msg.startedAt)
    }

    @Test
    fun `next and previous name the song they were pressed on, and older forms stay as they were`() {
        assertEquals("""{"t":"next","from":"q1"}""", Protocol.next("q1"))
        assertEquals("""{"t":"prev","from":"q1"}""", Protocol.prev("q1"))
        assertEquals("""{"t":"next"}""", Protocol.next())
        assertEquals("""{"t":"ping","c0":5,"rtt":42}""", Protocol.ping(5, 42.7))
        assertEquals("""{"t":"ping","c0":5}""", Protocol.ping(5))
        assertEquals("""{"t":"prev"}""", Protocol.prev())
    }

    @Test
    fun `builds the queue messages`() {
        assertEquals("""{"t":"jump","id":"q9"}""", Protocol.jump("q9"))
        assertEquals("""{"t":"queue.clear"}""", Protocol.queueClear())
        assertEquals("""{"t":"queue.move","id":"q3","toIndex":0}""", Protocol.queueMove("q3", 0))
        assertEquals(
            """{"t":"queue.swap","id":"q3","track":{"videoId":"vid","title":"T","artist":"A","durMs":5}}""",
            Protocol.queueSwap("q3", TrackRef("vid", "T", "A", null, 5)),
        )
        val next = Protocol.queueAdd("bNp9pn0ni3I", "Song", "Artist", null, 1000, playNext = true)
        assertTrue(next.contains(""""next":true"""), next)
        assertTrue(!Protocol.queueAdd("bNp9pn0ni3I", "Song", "Artist", null, 1000).contains("\"next\""))
    }

    @Test
    fun `builds the playlist and repeat messages`() {
        assertEquals("""{"t":"repeat","mode":"one"}""", Protocol.repeat("one"))
        val many = Protocol.queueAddMany(
            listOf(TrackRef("bNp9pn0ni3I", "A", "X", null, 1000), TrackRef("UoXllQoqEBY", "B", "Y", "http://t/1.jpg", 2000)),
            playNext = true,
        )
        assertEquals(
            """{"t":"queue.addMany","tracks":[{"videoId":"bNp9pn0ni3I","title":"A","artist":"X","durMs":1000},""" +
                """{"videoId":"UoXllQoqEBY","title":"B","artist":"Y","thumb":"http://t/1.jpg","durMs":2000}],"next":true}""",
            many,
        )
    }

    @Test
    fun `repeat defaults to off for a server that does not send it`() {
        val text = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0},"members":[]}"""
        assertEquals("off", (Protocol.parse(text) as ServerMessage.State).state.repeat)
        val one = text.replace(""""epoch":0}""", """"epoch":0,"repeat":"one"}""")
        assertEquals("one", (Protocol.parse(one) as ServerMessage.State).state.repeat)
    }

    @Test
    fun `an older server without a protocol field still parses`() {
        val text = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0},"members":[]}"""
        val msg = Protocol.parse(text)
        assertIs<ServerMessage.State>(msg)
        assertEquals(0, msg.protocol)
    }

    @Test
    fun `builds the join with and without the create flag`() {
        assertEquals("""{"t":"join","clientId":"c","name":"N","caps":["e2ee","bgseal","login","ahead"]}""", Protocol.join("c", "N"))
        assertEquals("""{"t":"join","clientId":"c","name":"N","create":true,"caps":["e2ee","bgseal","login","ahead"]}""", Protocol.join("c", "N", create = true))
        assertEquals("""{"t":"join","clientId":"c","name":"N","create":false,"caps":["e2ee","bgseal","login","ahead"]}""", Protocol.join("c", "N", create = false))
        // The session of the account rides along (PROTOCOL.md 5p); a device that has none sends none
        assertEquals("""{"t":"join","clientId":"c","name":"N","caps":["e2ee","bgseal","login","ahead"],"session":"s1.x.y"}""", Protocol.join("c", "N", session = "s1.x.y"))
    }

    @Test
    fun `sends what a message carries, asks for tickets for pictures and reads them`() {
        val song = buildJsonObject { put("k", "song"); put("v", "bNp9pn0ni3I") }
        assertEquals("""{"t":"chat","text":"hi","cid":"c1","x":{"k":"song","v":"bNp9pn0ni3I"}}""", Protocol.chat("hi", "c1", x = song))
        assertEquals("""{"t":"chat","text":"hi","cid":"c1"}""", Protocol.chat("hi", "c1"))
        assertEquals("""{"t":"media.put","id":"r1","files":[{"n":1500},{"n":900}]}""", Protocol.mediaPut(listOf(1500L, 900L), "r1"))
        val ticket = Protocol.parse("""{"t":"media.ticket","id":"r1","tickets":[{"m":"abcdefghijklmnopqrstuv","url":"/media/ABC234/abcdefghijklmnopqrstuv?n=1500&e=9","token":"tok"}]}""")
        assertEquals("r1", (ticket as ServerMessage.MediaTicket).id)
        assertEquals("tok", ticket.tickets.single().token)
        val message = Protocol.parse("""{"t":"chat","msg":{"id":3,"by":"a","name":"A","text":"📷 Photo","at":1,"x":{"k":"album","items":[]}}}""")
        assertEquals("album", ((message as ServerMessage.Chat).msg.x?.get("k") as JsonPrimitive).content)
    }

    @Test
    fun `the picture behind the chat goes in the clear or sealed, and comes back marked`() {
        assertEquals("""{"t":"room.theme","theme":"ocean","bg":"AAAA"}""", Protocol.roomTheme("ocean", "AAAA"))
        assertEquals("""{"t":"room.theme","theme":"ocean","bgs":"AQE"}""", Protocol.roomTheme("ocean", "AQE", sealed = true))
        assertEquals("""{"t":"room.theme","theme":"ocean","bgs":null}""", Protocol.roomTheme("ocean", null, sealed = true))
        val avatar = Protocol.parse("""{"t":"avatar","id":"room:bg","av":"3fa9c01e","data":"AQE","sealed":true}""") as ServerMessage.Avatar
        assertTrue(avatar.sealed)
        assertFalse((Protocol.parse("""{"t":"avatar","id":"a1","av":"x","data":"y"}""") as ServerMessage.Avatar).sealed)
    }

    @Test
    fun `tells the room the version of the app, and reads the version of the others`() {
        assertEquals("""{"t":"join","clientId":"c","name":"N","caps":["e2ee","bgseal","login","ahead"],"app":"1.26.0"}""", Protocol.join("c", "N", app = "1.26.0"))
        val msg = Protocol.parse("""{"t":"members","members":[{"id":"a","name":"A","ready":true,"app":"1.25.0"},{"id":"b","name":"B","ready":true}]}""")
        val members = (msg as ServerMessage.Members).members
        assertEquals("1.25.0", members[0].app)
        assertEquals(null, members[1].app)
    }

    @Test
    fun `parses chat messages, the chat history and reactions`() {
        val chat = Protocol.parse("""{"t":"chat","msg":{"id":3,"by":"a1","name":"Ann","text":"hi","at":1790660600123,"cid":"c-1"}}""")
        assertEquals(ServerMessage.Chat(ChatMessage(3, "a1", "Ann", "hi", 1790660600123, "c-1")), chat)
        val history = Protocol.parse("""{"t":"chat.history","msgs":[{"id":1,"by":"b2","name":"Ben","text":"yo","at":5}]}""")
        assertEquals(ServerMessage.ChatHistory(listOf(ChatMessage(1, "b2", "Ben", "yo", 5, null))), history)
        assertEquals(ServerMessage.React("a1", "heart", 3), Protocol.parse("""{"t":"react","by":"a1","e":"heart","n":3}"""))
        assertEquals(ServerMessage.React("a1", "fire", 1), Protocol.parse("""{"t":"react","by":"a1","e":"fire"}"""))
    }

    @Test
    fun `builds the chat and reaction messages`() {
        assertEquals("""{"t":"chat","text":"hi \"you\"","cid":"c-1"}""", Protocol.chat("hi \"you\"", "c-1"))
        assertEquals("""{"t":"react","e":"clap","n":4}""", Protocol.react("clap", 4))
    }

    @Test
    fun `parses the replies, the reactions to a message and the receipts of protocol 12`() {
        val reply = Protocol.parse(
            """{"t":"chat","msg":{"id":4,"by":"b2","name":"Ben","text":"yes","at":9,"re":{"id":3,"by":"a1","name":"Ann","text":"hi"},"rx":{"a1":"fire"}}}""",
        ) as ServerMessage.Chat
        assertEquals(ChatQuote(3, "a1", "Ann", "hi"), reply.msg.re)
        assertEquals(mapOf("a1" to "fire"), reply.msg.rx)
        // A message from before protocol 12 has neither
        val old = (Protocol.parse("""{"t":"chat","msg":{"id":1,"by":"a1","name":"Ann","text":"hi","at":5}}""") as ServerMessage.Chat).msg
        assertEquals(null, old.re)
        assertEquals(emptyMap(), old.rx)

        val update = Protocol.parse("""{"t":"chat.update","msg":{"id":3,"by":"a1","name":"Ann","text":"hi","at":5,"rx":{"b2":"\uD83C\uDF55"}}}""")
        assertEquals(mapOf("b2" to "\uD83C\uDF55"), (update as ServerMessage.ChatUpdate).msg.rx)

        val receipts = Protocol.parse("""{"t":"chat.receipts","receipts":{"a1":{"d":4,"r":4},"b2":{"d":4,"r":2}}}""") as ServerMessage.ChatReceipts
        assertEquals(mapOf("a1" to ChatReceipt(4, 4), "b2" to ChatReceipt(4, 2)), receipts.receipts)
        val history = Protocol.parse("""{"t":"chat.history","msgs":[],"receipts":{"a1":{"d":1,"r":0}}}""") as ServerMessage.ChatHistory
        assertEquals(mapOf("a1" to ChatReceipt(1, 0)), history.receipts)
    }

    @Test
    fun `parses the older chat pages and the more flag of protocol 14, and asks for a page`() {
        val history = Protocol.parse("""{"t":"chat.history","msgs":[],"more":true}""") as ServerMessage.ChatHistory
        assertEquals(true, history.more)
        // A server older than protocol 14 says nothing of older messages
        assertEquals(false, (Protocol.parse("""{"t":"chat.history","msgs":[]}""") as ServerMessage.ChatHistory).more)
        val page = Protocol.parse("""{"t":"chat.page","before":21,"msgs":[{"id":20,"by":"a1","name":"Ann","text":"old","at":5}],"more":false}""")
        assertEquals(ServerMessage.ChatPage(21, listOf(ChatMessage(20, "a1", "Ann", "old", 5, null)), false), page)
        assertEquals("""{"t":"chat.before","id":21}""", Protocol.chatBefore(21))
        assertEquals("""{"t":"chat.before","id":21,"n":20}""", Protocol.chatBefore(21, 20))
    }

    @Test
    fun `builds the reply, the reaction to a message, the receipt and the autoplay messages`() {
        assertEquals("""{"t":"chat","text":"yes","cid":"c","reply":3}""", Protocol.chat("yes", "c", reply = 3))
        assertEquals("""{"t":"chat.react","id":3,"e":"fire"}""", Protocol.chatReact(3, "fire"))
        assertEquals("""{"t":"chat.react","id":3,"e":null}""", Protocol.chatReact(3, null))
        assertEquals("""{"t":"chat.receipt","delivered":5}""", Protocol.chatReceipt(delivered = 5))
        assertEquals("""{"t":"chat.receipt","read":5}""", Protocol.chatReceipt(read = 5))
        val track = TrackRef("aaaaaaaaaaa", "A", "x", null, 1000)
        assertEquals(false, Protocol.queueAddMany(listOf(track)).contains("auto"))
        assertEquals(true, Protocol.queueAddMany(listOf(track), auto = true).endsWith(""","auto":true}"""))
    }

    @Test
    fun `an item of the queue knows whether autoplay added it`() {
        val state = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[{"id":"q1","videoId":"aaaaaaaaaaa","title":"A","artist":"x","durMs":1,"addedBy":"a"},{"id":"q2","videoId":"bbbbbbbbbbb","title":"B","artist":"x","durMs":1,"addedBy":"a","auto":true}],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0},"members":[]}"""
        assertEquals(listOf(false, true), (Protocol.parse(state) as ServerMessage.State).state.queue.map { it.auto })
    }

    @Test
    fun `builds the owner and room messages`() {
        assertEquals("""{"t":"bye"}""", Protocol.bye())
        assertEquals("""{"t":"kick","id":"dev-b"}""", Protocol.kick("dev-b"))
        assertEquals("""{"t":"room.name","name":"Family"}""", Protocol.roomName("Family"))
        assertEquals("""{"t":"room.settings","guestControl":"add"}""", Protocol.roomSettings("add"))
        assertEquals("""{"t":"room.theme","theme":"c-1e88e5-d81b60","bg":null}""", Protocol.roomTheme("c-1e88e5-d81b60", null))
        assertEquals("""{"t":"room.theme","theme":"ocean","bg":"QUJD"}""", Protocol.roomTheme("ocean", "QUJD"))
    }

    @Test
    fun `parses the theme of the chat, and an older server without one`() {
        val text = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0,"theme":"ocean","bg":"3fa9c01e"},"members":[]}"""
        val state = (Protocol.parse(text) as ServerMessage.State).state
        assertEquals("ocean", state.theme)
        assertEquals("3fa9c01e", state.bg)
        val older = Protocol.parse(text.replace(""","theme":"ocean","bg":"3fa9c01e"""", "")) as ServerMessage.State
        assertEquals(null, older.state.theme)
        assertEquals(null, older.state.bg)
    }

    @Test
    fun `parses the owner name and guest control, and an older server without them`() {
        val text = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0,"name":"Family","ownerId":"a","guestControl":"add"},"members":[{"id":"a","name":"Anna","ready":false,"owner":true},{"id":"b","name":"Ben","ready":false}]}"""
        val msg = Protocol.parse(text) as ServerMessage.State
        assertEquals("Family", msg.state.name)
        assertEquals("a", msg.state.ownerId)
        assertEquals("add", msg.state.guestControl)
        assertEquals(listOf(true, false), msg.members.map { it.owner })

        val older = Protocol.parse(text.replace(""","name":"Family","ownerId":"a","guestControl":"add"""", "")) as ServerMessage.State
        assertEquals(null, older.state.name)
        assertEquals(null, older.state.ownerId)
        assertEquals("all", older.state.guestControl)
    }

    @Test
    fun `builds the autoplay message and parses the room's setting and the request to fill the queue`() {
        assertEquals("""{"t":"autoplay","on":false}""", Protocol.autoplay(false))

        val text = """{"t":"state","serverNow":1,"you":"a","state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0,"autoplay":true},"members":[]}"""
        assertEquals(true, (Protocol.parse(text) as ServerMessage.State).state.autoplay)
        // A server older than protocol 9 does not say, which is not the same as saying it is off
        val older = Protocol.parse(text.replace(""","autoplay":true""", "")) as ServerMessage.State
        assertEquals(null, older.state.autoplay)

        val fill = Protocol.parse("""{"t":"autoplay.fill","epoch":5,"videoId":"bNp9pn0ni3I","title":"Song"}""")
        assertEquals(ServerMessage.AutoplayFill(5, "bNp9pn0ni3I", "Song"), fill)
    }

    @Test
    fun `builds an advanced report`() {
        val text = Protocol.advanced(epoch = 4, itemId = "q2", startedAt = 1790660600123)
        assertEquals("""{"t":"advanced","epoch":4,"itemId":"q2","startedAt":1790660600123}""", text)
    }

    @Test
    fun `parses a state message from the server`() {
        val text = """{"t":"state","serverNow":1790660604078,"you":"dev-a","state":{"queue":[{"id":"q1","videoId":"bNp9pn0ni3I","title":"Song","artist":"A","durMs":200000,"addedBy":"dev-a"}],"index":0,"phase":"playing","startedAt":1790660600000,"positionMs":0,"epoch":3},"members":[{"id":"dev-a","name":"Anna","ready":false}]}"""
        val msg = Protocol.parse(text)
        assertIs<ServerMessage.State>(msg)
        assertEquals("playing", msg.state.phase)
        assertEquals("bNp9pn0ni3I", msg.state.current?.videoId)
        assertEquals(1, msg.members.size)
    }

    @Test
    fun `parses transport messages`() {
        assertIs<ServerMessage.Start>(Protocol.parse("""{"t":"start","epoch":2,"startAt":1000,"positionMs":500}"""))
        assertIs<ServerMessage.Pause>(Protocol.parse("""{"t":"pause","epoch":2,"positionMs":500}"""))
        assertIs<ServerMessage.Pong>(Protocol.parse("""{"t":"pong","c0":1,"s1":2}"""))
        val prepare = Protocol.parse("""{"t":"prepare","epoch":2,"index":0,"item":{"id":"q","videoId":"bNp9pn0ni3I","title":"T","artist":"A","durMs":1000,"addedBy":"x"},"seekToMs":0}""")
        assertIs<ServerMessage.Prepare>(prepare)
    }

    @Test
    fun `unknown or broken input yields null instead of throwing`() {
        assertNull(Protocol.parse("not json"))
        assertNull(Protocol.parse("""{"t":"something-new"}"""))
        assertNull(Protocol.parse("""{"t":"start","epoch":"x"}"""))
        assertNull(Protocol.parse("""{"no":"type"}"""))
    }

    @Test
    fun `client messages are valid JSON with the expected type`() {
        val join = Protocol.join("dev-a", "Anna")
        assertTrue(join.contains("\"t\":\"join\"") && join.contains("\"clientId\":\"dev-a\""))
        val add = Protocol.queueAdd("bNp9pn0ni3I", "Song", "Artist", null, 200000)
        assertNotNull(add)
        assertFalse(add.contains("thumb"))
        assertTrue(Protocol.ready(7).contains("\"epoch\":7"))
    }
}

class DriftFilterTest {

    @Test
    fun `averages a sawtooth down to its mean`() {
        val f = DriftFilter(size = 8)
        // Sawtooth around -200ms: rises 65ms per sample then drops
        val wave = listOf(-318L, -256, -192, -122, -323, -255, -191, -130)
        wave.forEachIndexed { i, d -> f.add(i * 500L, d) }
        val estimate = f.estimate(8 * 500L)!!
        assertTrue(kotlin.math.abs(estimate - (-224)) < 15, "estimate $estimate")
    }

    @Test
    fun `is not full until the window fills`() {
        val f = DriftFilter(size = 4, minSamplesForLargeDrift = 2)
        f.add(0, 100)
        assertTrue(!f.isFull && !f.hasLargeDriftEvidence)
        f.add(500, 100)
        assertTrue(!f.isFull && f.hasLargeDriftEvidence)
        f.add(1000, 100)
        f.add(1500, 100)
        assertTrue(f.isFull)
    }

    @Test
    fun `speed changes are not mistaken for drift`() {
        val f = DriftFilter(size = 4)
        f.setSpeed(0, 0.97f)
        // True uncorrected drift is a constant +100ms; slowing by 3% removes 15ms per 500ms
        for (i in 1..4) f.add(i * 500L, 100 - 15L * i)
        val estimate = f.estimate(2000)!!
        assertTrue(kotlin.math.abs(estimate - 40) < 2, "estimate $estimate")
    }

    @Test
    fun `reset forgets old readings`() {
        val f = DriftFilter()
        f.add(0, 500)
        f.reset(1000)
        assertEquals(null, f.estimate(1000))
    }
}
