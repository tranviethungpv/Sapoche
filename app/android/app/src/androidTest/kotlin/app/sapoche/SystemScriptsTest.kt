package app.sapoche

import androidx.test.platform.app.InstrumentationRegistry
import app.sapoche.core.ScriptFailure
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

/** The sandbox of the phone's WebView, and the solver the app carries in it. */
class SystemScriptsTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Before
    fun thisAndroidHasTheSandbox() = assumeTrue("no sandbox here", SystemScripts.supported())

    private fun failureOf(block: suspend () -> Unit): ScriptFailure = runBlocking {
        runCatching { block() }.exceptionOrNull() as? ScriptFailure ?: throw AssertionError("the script did not fail as one")
    }

    @Test
    fun scriptsRunInOrderAndTheNextRunSeesNothingOfThem() = runBlocking {
        val scripts = SystemScripts(context)
        assertEquals("42", scripts.run(listOf("var a = 40;", "String(a + 2)")))
        assertEquals("no network and no files either", "undefined undefined undefined", scripts.run(listOf("[typeof a, typeof fetch, typeof require].join(' ')")))
    }

    @Test
    fun aScriptThatFailsSaysWhyAndTheNextOneRuns() = runBlocking {
        val scripts = SystemScripts(context)
        val failure = failureOf { scripts.run(listOf("throw new Error('no such player')")) }
        assertTrue(failure.message, "no such player" in failure.message.orEmpty())
        assertEquals("fine", scripts.run(listOf("'fine'")))
    }

    @Test
    fun aScriptThatDoesNotEndIsStoppedAndTheNextOneRuns() = runBlocking {
        val scripts = SystemScripts(context, limitMs = 5_000)
        val failure = failureOf { scripts.run(listOf("while (true) {}")) }
        assertEquals("a script did not end in 5 seconds", failure.message)
        assertEquals("fine", scripts.run(listOf("'fine'")))
    }

    @Test
    fun aScriptOfMegabytesGetsThereAndItsAnswerBack() = runBlocking {
        val long = "x".repeat(3_000_000)
        assertEquals(long, SystemScripts(context).run(listOf("var text = '$long';", "text")))
    }

    @Test
    fun theSolverOfTheAppOpensTheLocksOfAPlayer() = runBlocking {
        val solver = context.assets.open("flutter_assets/assets/solver.js").bufferedReader().use { it.readText() }
        val scripts = SystemScripts(context)
        suspend fun solve(request: JSONObject) = JSONObject(scripts.run(listOf(solver, "solve($request)")))
        val made = solve(JSONObject().put("type", "player").put("player", PLAYER).put("requests", JSONArray()).put("output_preprocessed", true))
        val requests = JSONArray()
            .put(JSONObject().put("type", "n").put("challenges", JSONArray(listOf("LockedN-42"))))
            .put(JSONObject().put("type", "sig").put("challenges", JSONArray(listOf("=Locked-140_signature="))))
        val opened = solve(JSONObject().put("type", "preprocessed").put("preprocessed_player", made.getString("preprocessed_player")).put("requests", requests))
        val (n, signature) = List(2) { opened.getJSONArray("responses").getJSONObject(it).getJSONObject("data") }
        assertEquals("24-NdekcoLx", n.getString("LockedN-42"))
        assertEquals("rutangis_041-dekcoL=", signature.getString("=Locked-140_signature="))
    }

    private companion object {
        /** The player of `TvStreamsTest`: `n` is turned round and gets an x, the signature is turned round and loses two letters. */
        val PLAYER = """
            var _yt_player={};(function(g){var window=this;
            var U=function(a){this.a=a;this.b={}};
            U.prototype.set=function(k,v){this.b[k]=v};
            U.prototype.get=function(k){return this.b[k]};
            U.prototype.clone=function(){var c=new U(this.a);for(var k in this.b)c.b[k]=this.b[k];return c};
            U.prototype.W=function(){var n=this.b.n;n&&(this.b.n=n.split("").reverse().join("")+"x")};
            var S=function(a){a=a.split("");a.reverse();a.splice(0,2);return a.join("")};
            var F=function(a,b,c){var u=new U(a);u.set("alr","yes");c&&u.set(b,encodeURIComponent(S(decodeURIComponent(c))));return u};
            g.cfg={signatureTimestamp:20802};g.F=F;})(_yt_player);
        """.trimIndent()
    }
}
