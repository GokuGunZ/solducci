package com.gokugunz.solducci

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the app and the capture window, two Flutter engines in this process,
 * share one Supabase session. The refresh token rotates: two independent
 * refreshers make the server revoke the session and sign the user out.
 *
 * Holds no token. Main thread only.
 */
object SessionBroker {
    private const val MAIN_REPLY_TIMEOUT_MS = 10_000L

    private class Waiter(val owner: Any, val grant: (Int) -> Unit)

    private val handler = Handler(Looper.getMainLooper())
    private val waiting = mutableListOf<Waiter>()
    private var owner: Any? = null
    private var epoch = 0

    private var main: MethodChannel? = null
    private var mainReady = false

    /** Grants the lock to [requester], after [maxWaitMs] even if it is still held. */
    fun acquire(requester: Any, maxWaitMs: Long, grant: (Int) -> Unit) {
        if (owner == null) return give(requester, grant)
        val waiter = Waiter(requester, grant)
        waiting.add(waiter)
        handler.postDelayed({
            // The epoch moves on, so whoever was late cannot use its result.
            if (waiting.remove(waiter)) give(requester, grant)
        }, maxWaitMs)
    }

    private fun give(to: Any, grant: (Int) -> Unit) {
        owner = to
        epoch++
        grant(epoch)
    }

    fun isCurrent(candidate: Int) = owner != null && candidate == epoch

    fun release(candidate: Int) {
        if (!isCurrent(candidate)) return
        owner = null
        if (waiting.isNotEmpty()) waiting.removeAt(0).let { give(it.owner, it.grant) }
    }

    /** An engine that is gone can neither release the lock nor use it. */
    fun engineGone(requester: Any) {
        waiting.removeAll { it.owner === requester }
        if (owner === requester) release(epoch)
    }

    fun mainStarting(channel: MethodChannel) {
        main = channel
        mainReady = false
    }

    fun mainReady(channel: MethodChannel) {
        if (main === channel) mainReady = true
    }

    /** A new activity may have replaced [channel] already. */
    fun mainGone(channel: MethodChannel) {
        if (main === channel) {
            main = null
            mainReady = false
        }
    }

    /** [what] changed: `expenses`, or seeds when null. */
    fun notifySeedsChanged(what: String?) {
        if (mainReady) main?.invokeMethod("seedsChanged", what)
    }

    /** Asks the app for its session and replies with who answered. */
    fun mainSession(refresh: Boolean, reply: (Map<String, Any?>) -> Unit) {
        val channel = main ?: return reply(mapOf("who" to "none"))
        if (!mainReady) return reply(mapOf("who" to "wait"))
        var answered = false
        fun answer(value: Map<String, Any?>) {
            if (answered) return
            answered = true
            reply(value)
        }
        handler.postDelayed({ answer(mapOf("who" to "timeout")) }, MAIN_REPLY_TIMEOUT_MS)
        channel.invokeMethod("getSession", refresh, object : MethodChannel.Result {
            override fun success(result: Any?) {
                val session = (result as? Map<*, *>).orEmpty()
                    .entries.associate { it.key.toString() to it.value }
                answer(session + ("who" to "main"))
            }

            override fun error(code: String, message: String?, details: Any?) =
                answer(mapOf("who" to "timeout"))

            override fun notImplemented() = answer(mapOf("who" to "timeout"))
        })
    }
}
