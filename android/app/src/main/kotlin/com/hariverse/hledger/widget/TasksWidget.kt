package com.hariverse.hledger.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.currentState
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import es.antonborri.home_widget.HomeWidgetGlanceState
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition

/** The next few open tasks. A bright mark is high priority. */
class TasksWidget : GlanceAppWidget() {

    override val stateDefinition = HomeWidgetGlanceStateDefinition()

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent { Content(context, currentState()) }
    }

    @Composable
    private fun Content(context: Context, state: HomeWidgetGlanceState) {
        val prefs = state.preferences
        fun read(key: String) = prefs.getString(key, null).orEmpty()

        val ink = Ink(prefs)
        val tasks = (1..5)
            .map { read("task_$it") to read("task_pri_$it") }
            .filter { it.first.isNotEmpty() }

        Column(
            modifier = GlanceModifier
                .fillMaxSize()
                .background(ink.canvas)
                .cornerRadius(26.dp)
                .padding(18.dp)
                .clickable(openApp(context, "tasks")),
        ) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(GlanceModifier.defaultWeight()) {
                    Figure(if (tasks.isEmpty()) "Nothing to do" else "${read("pending_tasks")} to do", 20, ink.primary)
                }
                Text(
                    "Add",
                    GlanceModifier.pill(ink.raised).clickable(openApp(context, "task")),
                    TextStyle(color = ink.primary, fontWeight = FontWeight.Bold),
                )
            }
            Spacer(GlanceModifier.height(8.dp))
            for ((title, priority) in tasks) {
                Row(
                    GlanceModifier.fillMaxWidth().padding(vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        GlanceModifier.size(6.dp).cornerRadius(3.dp)
                            .background(if (priority == "high") ink.accent else ink.quiet),
                    ) {}
                    Spacer(GlanceModifier.width(10.dp))
                    Text(title, style = TextStyle(color = ink.primary, fontSize = 15.sp), maxLines = 1)
                }
            }
        }
    }
}
