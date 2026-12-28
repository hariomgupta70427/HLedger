package com.hariverse.hledger.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** What is left to spend today, and a way to log a payment. */
class ExpenseWidget : GlanceAppWidget() {

    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent { Content(context, currentState()) }
    }

    @Composable
    private fun Content(context: Context, state: HomeWidgetGlanceState) {
        val prefs = state.preferences
        fun read(key: String) = prefs.getString(key, null).orEmpty()

        // The app writes these figures. After midnight, until it runs again,
        // they describe yesterday and must not be shown as today's.
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val fresh = read("as_of") == today
        val sameMonth = read("as_of").take(7) == today.take(7)
        val (caption, figure) = when {
            !fresh -> "Today" to "Tap to update"
            else -> read("lead_caption").ifEmpty { "Spent today" } to
                read("lead_figure").ifEmpty { "₹0" }
        }
        val level = read("lead_level").toFloatOrNull()
        val ink = Ink(prefs)

        Column(
            modifier = GlanceModifier
                .fillMaxSize()
                .background(ink.canvas)
                .cornerRadius(26.dp)
                .padding(18.dp)
                .clickable(openApp(context, "home")),
        ) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(GlanceModifier.defaultWeight()) {
                    Note(caption, ink.quiet)
                    Figure(figure, if (fresh) 32 else 20, ink.primary)
                }
                Text(
                    "Add",
                    GlanceModifier.pill(ink.accent).clickable(openApp(context, "add")),
                    TextStyle(color = ink.onAccent, fontWeight = FontWeight.Bold),
                )
            }
            Spacer(GlanceModifier.defaultWeight())
            if (fresh && level != null && level > 0f) {
                LinearProgressIndicator(
                    progress = level,
                    modifier = GlanceModifier.fillMaxWidth().height(8.dp).cornerRadius(4.dp),
                    color = ink.accent,
                    backgroundColor = ink.raised,
                )
                Spacer(GlanceModifier.defaultWeight())
            }
            Row(GlanceModifier.fillMaxWidth()) {
                Column(GlanceModifier.defaultWeight()) {
                    Note("This month", ink.quiet)
                    Figure(if (sameMonth) read("month_spend").ifEmpty { "₹0" } else "–", 16, ink.primary)
                }
                Column(GlanceModifier.defaultWeight()) {
                    Note("Received", ink.quiet)
                    Figure(if (sameMonth) read("month_income").ifEmpty { "₹0" } else "–", 16, ink.primary)
                }
            }
        }
    }
}
