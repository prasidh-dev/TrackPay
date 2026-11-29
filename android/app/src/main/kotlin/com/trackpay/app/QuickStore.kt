package com.trackpay.app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Hand-off between the quick-add box (native, works while the app is closed) and the app.
 * The app pushes its categories/accounts here; the box saves entries here until the app takes them.
 */
object QuickStore {
    private const val PREFS = "trackpay_quick"

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun addPending(c: Context, entry: JSONObject) {
        val arr = JSONArray(prefs(c).getString("pending", "[]"))
        arr.put(entry)
        prefs(c).edit().putString("pending", arr.toString()).apply()
    }

    /** Returns the waiting entries and clears them. */
    @Synchronized
    fun takePending(c: Context): String {
        val s = prefs(c).getString("pending", "[]") ?: "[]"
        prefs(c).edit().putString("pending", "[]").commit()
        return s
    }

    fun setOptions(c: Context, json: String) = prefs(c).edit().putString("options", json).apply()

    fun options(c: Context): JSONObject =
        try { JSONObject(prefs(c).getString("options", "{}") ?: "{}") } catch (e: Exception) { JSONObject() }

    fun setLast(c: Context, key: String, value: String) = prefs(c).edit().putString("last_$key", value).apply()
    fun last(c: Context, key: String): String? = prefs(c).getString("last_$key", null)

    fun setEnabled(c: Context, on: Boolean) = prefs(c).edit().putBoolean("shake_on", on).apply()
    fun enabled(c: Context) = prefs(c).getBoolean("shake_on", false)
}
