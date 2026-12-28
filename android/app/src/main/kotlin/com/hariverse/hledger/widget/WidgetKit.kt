package com.hariverse.hledger.widget

import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.padding
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.hariverse.hledger.MainActivity
import es.antonborri.home_widget.actionStartActivity

/**
 * The widget's colours, chosen in the app and written there as #AARRGGBB, so a
 * widget follows the user's colour without this side knowing the palettes.
 *
 * These take a Color, not an Int: the Int overload of ColorProvider expects a
 * resource id, and a parsed colour passed to it fails to render the widget.
 */
internal class Ink(prefs: SharedPreferences) {
    private val read = { key: String, fallback: Long ->
        val value = prefs.getString("w_$key", null)?.removePrefix("#")?.toLongOrNull(16)
        ColorProvider(Color(value ?: fallback))
    }
    val canvas = read("canvas", 0xFF006A5E)
    val raised = read("raised", 0xFF1F7D72)
    val primary = read("ink", 0xFFFFFFFF)
    val quiet = read("quiet", 0xFFDCEBE8)
    val accent = read("accent", 0xFFFFFFFF)
    val onAccent = read("on_accent", 0xFF006A5E)
}

/** Opens the app at a route handled in `app_shell.dart`. */
internal fun openApp(context: Context, route: String): Action =
    actionStartActivity<MainActivity>(context, Uri.parse("hledger://$route"))

@Composable
internal fun Note(text: String, color: ColorProvider, modifier: GlanceModifier = GlanceModifier) =
    Text(text, modifier, TextStyle(color = color, fontSize = 13.sp), maxLines = 1)

@Composable
internal fun Figure(text: String, size: Int, color: ColorProvider) =
    Text(
        text,
        style = TextStyle(color = color, fontSize = size.sp, fontWeight = FontWeight.Bold),
        maxLines = 1,
    )

internal fun GlanceModifier.pill(color: ColorProvider): GlanceModifier =
    background(color).cornerRadius(22.dp).padding(horizontal = 18.dp, vertical = 11.dp)
