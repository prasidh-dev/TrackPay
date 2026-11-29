package com.trackpay.app

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import org.json.JSONObject
import java.util.UUID

/** The small "what did you spend?" box drawn over any app. Built in code so it opens instantly. */
class QuickAddOverlay(private val ctx: Context) {
    private val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var root: View? = null
    val isShowing get() = root != null

    private val dark = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    private val bg = if (dark) Color.parseColor("#1E2128") else Color.WHITE
    private val fg = if (dark) Color.parseColor("#F1F5F9") else Color.parseColor("#0F172A")
    private val muted = if (dark) Color.parseColor("#94A3B8") else Color.parseColor("#64748B")
    private val chipBg = if (dark) Color.parseColor("#2A2F38") else Color.parseColor("#EEF2F7")
    private val blue = Color.parseColor("#0E9F6E")
    private val red = Color.parseColor("#DC2626")
    private val green = Color.parseColor("#16A34A")
    private val indigo = Color.parseColor("#6366F1")

    private var type = "expense"
    private var category: String? = null
    private var account: String? = null
    private var daysAgo = 0
    private var sub: String? = null
    private var onTypeChanged: () -> Unit = {}

    private fun dp(v: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), ctx.resources.displayMetrics).toInt()

    private fun round(color: Int, r: Int) = GradientDrawable().apply { setColor(color); cornerRadius = dp(r).toFloat() }

    fun show() {
        val opts = QuickStore.options(ctx)
        val cats = opts.optJSONArray("categories")
        val accs = opts.optJSONArray("accounts")
        val currency = opts.optString("currency", "₹").ifEmpty { "₹" }
        category = QuickStore.last(ctx, "category")
        account = QuickStore.last(ctx, "account")
        if (accs != null && accs.length() > 0 && (0 until accs.length()).none { accs.getJSONObject(it).optString("id") == account }) {
            account = accs.getJSONObject(0).optString("id")
        }

        val outside = object : FrameLayout(ctx) {
            override fun dispatchKeyEvent(event: KeyEvent): Boolean {
                if (event.keyCode == KeyEvent.KEYCODE_BACK && event.action == KeyEvent.ACTION_UP) { close(); return true }
                return super.dispatchKeyEvent(event)
            }
        }
        outside.setBackgroundColor(Color.parseColor("#99000000"))
        outside.setOnClickListener { close() }

        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = round(bg, 24)
            setPadding(dp(20), dp(18), dp(20), dp(18))
            isClickable = true // taps on the card must not close it
        }

        // title
        val title = TextView(ctx).apply {
            text = "Quick add"
            setTextColor(fg); textSize = 18f; setTypeface(typeface, Typeface.BOLD)
        }
        card.addView(title)

        // expense / income
        val typeRow = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, dp(12), 0, 0) }
        val typeChips = mutableListOf<Pair<String, TextView>>()
        fun paintTypes() = typeChips.forEach { (k, v) ->
            val on = k == type
            val c = when (k) { "expense" -> red; "income" -> green; else -> indigo }
            v.background = round(if (on) c else chipBg, 18)
            v.setTextColor(if (on) Color.WHITE else fg)
        }
        for ((k, label) in listOf("expense" to "Expense", "income" to "Income", "investment" to "Invest")) {
            val chip = chip(label)
            chip.setOnClickListener { type = k; paintTypes(); onTypeChanged() }
            typeChips.add(k to chip); typeRow.addView(chip)
        }
        paintTypes()
        card.addView(typeRow)

        // amount
        val amount = EditText(ctx).apply {
            hint = "$currency 0"
            setHintTextColor(muted); setTextColor(fg)
            textSize = 30f; setTypeface(typeface, Typeface.BOLD)
            inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL
            background = null
            setPadding(0, dp(10), 0, dp(4))
            imeOptions = EditorInfo.IME_ACTION_NEXT
        }
        card.addView(amount)

        val note = EditText(ctx).apply {
            hint = "What for? (e.g. Red Bull, Claude subscription)"
            setHintTextColor(muted); setTextColor(fg); textSize = 15f
            background = round(chipBg, 12)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_DONE
        }
        card.addView(note)

        // investing: pick the kind (Mutual fund / Stocks / FD) instead of a category
        val inv = opts.optJSONObject("investment")
        val kinds = inv?.optJSONArray("kinds")
        val invSection = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL; visibility = View.GONE }
        if (inv != null && kinds != null && kinds.length() > 0) {
            invSection.addView(label("Invested in"))
            val chips = mutableListOf<Pair<String, TextView>>()
            fun paint() = chips.forEach { (k, v) ->
                val on = k == sub
                v.background = round(if (on) indigo else chipBg, 18); v.setTextColor(if (on) Color.WHITE else fg)
            }
            invSection.addView(scrollRow { row ->
                for (i in 0 until kinds.length()) {
                    val k = kinds.getString(i)
                    val c = chip(k)
                    c.setOnClickListener { sub = if (sub == k) null else k; paint() }
                    chips.add(k to c); row.addView(c)
                }
            })
            paint()
        }
        card.addView(invSection)

        // category
        val catSection = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        card.addView(catSection)
        onTypeChanged = {
            val investing = type == "investment"
            invSection.visibility = if (investing && inv != null) View.VISIBLE else View.GONE
            catSection.visibility = if (investing && inv != null) View.GONE else View.VISIBLE
            note.hint = when (type) {
                "income" -> "From? (e.g. March salary)"
                "investment" -> "Which fund / stock? (optional)"
                else -> "What for? (e.g. Red Bull, Claude subscription)"
            }
        }
        if (cats != null && cats.length() > 0) {
            catSection.addView(label("Category"))
            val chips = mutableListOf<Pair<String, TextView>>()
            fun paint() = chips.forEach { (id, v) ->
                val on = id == category
                v.background = round(if (on) blue else chipBg, 18); v.setTextColor(if (on) Color.WHITE else fg)
            }
            catSection.addView(scrollRow { row ->
                for (i in 0 until cats.length()) {
                    val o = cats.getJSONObject(i)
                    val id = o.optString("id")
                    val c = chip(o.optString("name"))
                    c.setOnClickListener { category = id; paint() }
                    chips.add(id to c); row.addView(c)
                }
            })
            paint()
        }

        // account
        if (accs != null && accs.length() > 1) {
            card.addView(label("Paid from / received in"))
            val chips = mutableListOf<Pair<String, TextView>>()
            fun paint() = chips.forEach { (id, v) ->
                val on = id == account
                v.background = round(if (on) blue else chipBg, 18); v.setTextColor(if (on) Color.WHITE else fg)
            }
            card.addView(scrollRow { row ->
                for (i in 0 until accs.length()) {
                    val o = accs.getJSONObject(i)
                    val id = o.optString("id")
                    val c = chip(o.optString("name"))
                    c.setOnClickListener { account = id; paint() }
                    chips.add(id to c); row.addView(c)
                }
            })
            paint()
        }

        // when
        card.addView(label("When"))
        val dayChips = mutableListOf<Pair<Int, TextView>>()
        fun paintDays() = dayChips.forEach { (d, v) ->
            val on = d == daysAgo
            v.background = round(if (on) blue else chipBg, 18); v.setTextColor(if (on) Color.WHITE else fg)
        }
        card.addView(scrollRow { row ->
            for ((d, l) in listOf(0 to "Today", 1 to "Yesterday", 2 to "2 days ago")) {
                val c = chip(l)
                c.setOnClickListener { daysAgo = d; paintDays() }
                dayChips.add(d to c); row.addView(c)
            }
        })
        paintDays()

        // buttons
        val buttons = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.END; setPadding(0, dp(16), 0, 0) }
        val cancel = TextView(ctx).apply {
            text = "Cancel"; setTextColor(muted); textSize = 15f
            setPadding(dp(18), dp(12), dp(18), dp(12))
            setOnClickListener { close() }
        }
        val save = TextView(ctx).apply {
            text = "Save"; setTextColor(Color.WHITE); textSize = 15f; setTypeface(typeface, Typeface.BOLD)
            background = round(blue, 22)
            setPadding(dp(28), dp(12), dp(28), dp(12))
        }
        save.setOnClickListener {
            val amt = amount.text.toString().replace(",", "").toDoubleOrNull()
            if (amt == null || amt <= 0) {
                amount.error = "Enter the amount"; return@setOnClickListener
            }
            val now = System.currentTimeMillis() - daysAgo * 86_400_000L
            val e = JSONObject()
                .put("id", UUID.randomUUID().toString())
                .put("date", now)
                .put("type", type)
                .put("amount", amt)
                .put("categoryId", if (type == "investment" && opts.optJSONObject("investment") != null)
                    opts.getJSONObject("investment").optString("categoryId") else (category ?: ""))
                .put("sub", if (type == "investment") (sub ?: "") else "")
                .put("accountId", account ?: "")
                .put("note", note.text.toString().trim())
            QuickStore.addPending(ctx, e)
            category?.let { QuickStore.setLast(ctx, "category", it) }
            account?.let { QuickStore.setLast(ctx, "account", it) }
            Toast.makeText(ctx, "Saved $currency${fmt(amt)}", Toast.LENGTH_SHORT).show()
            close()
        }
        note.setOnEditorActionListener { _, id, _ -> if (id == EditorInfo.IME_ACTION_DONE) { save.performClick(); true } else false }
        buttons.addView(cancel); buttons.addView(save)
        card.addView(buttons)

        // the card scrolls if the keyboard leaves too little room
        val scroll = ScrollView(ctx).apply { isVerticalScrollBarEnabled = false; addView(card) }
        val lp = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        lp.setMargins(dp(12), dp(12), dp(12), dp(12))
        outside.addView(scroll, lp)

        // keep the card above the keyboard: overlay windows are not resized for it, so lift it ourselves
        var imeFromInsets = 0
        var barsTop = 0
        var barsBottom = 0
        fun applyLift() {
            val r = Rect()
            outside.getWindowVisibleDisplayFrame(r)
            val fromFrame = (outside.rootView.height - r.bottom).coerceAtLeast(0)
            val bottom = maxOf(imeFromInsets, fromFrame, barsBottom)
            if (outside.paddingBottom != bottom || outside.paddingTop != barsTop) outside.setPadding(0, barsTop, 0, bottom)
        }
        outside.setOnApplyWindowInsetsListener { _, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                imeFromInsets = insets.getInsets(WindowInsets.Type.ime()).bottom
                val bars = insets.getInsets(WindowInsets.Type.systemBars())
                barsTop = bars.top; barsBottom = bars.bottom
            } else {
                @Suppress("DEPRECATION")
                imeFromInsets = insets.systemWindowInsetBottom
            }
            applyLift()
            insets
        }
        outside.viewTreeObserver.addOnGlobalLayoutListener { applyLift() }

        val winType = if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT,
            winType, WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN, PixelFormat.TRANSLUCENT
        )
        params.softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING or WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE
        if (Build.VERSION.SDK_INT >= 30) params.fitInsetsTypes = 0 // we handle the bars and keyboard ourselves
        wm.addView(outside, params)
        root = outside

        amount.requestFocus()
        amount.postDelayed({
            (ctx.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).showSoftInput(amount, InputMethodManager.SHOW_IMPLICIT)
        }, 150)
    }

    fun close() {
        val r = root ?: return
        root = null
        try { wm.removeView(r) } catch (_: Exception) {}
    }

    private fun fmt(v: Double) = if (v % 1.0 == 0.0) "%,d".format(v.toLong()) else "%,.2f".format(v)

    private fun label(t: String) = TextView(ctx).apply {
        text = t; setTextColor(muted); textSize = 12.5f; setTypeface(typeface, Typeface.BOLD)
        setPadding(0, dp(14), 0, dp(6))
    }

    private fun chip(t: String) = TextView(ctx).apply {
        text = t; textSize = 14f; setTextColor(fg)
        setPadding(dp(14), dp(8), dp(14), dp(8))
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(8) }
    }

    private fun scrollRow(fill: (LinearLayout) -> Unit): View {
        val row = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
        fill(row)
        return HorizontalScrollView(ctx).apply { isHorizontalScrollBarEnabled = false; addView(row) }
    }
}
