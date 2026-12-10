package com.matthewdailytools.seareader

import android.os.Bundle
import android.view.View
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import kotlin.math.roundToInt

internal class FixedPagePanAccessibility(
    private val position: () -> Position,
    private val move: (Float, Float) -> Unit,
) : View.AccessibilityDelegate() {
    data class Position(val x: Float, val y: Float, val limitX: Float, val limitY: Float) {
        val canScroll get() = limitX > 0f || limitY > 0f
    }

    override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
        super.onInitializeAccessibilityNodeInfo(host, info)
        populateScrollActions(info)
    }

    fun populateScrollActions(info: AccessibilityNodeInfo) {
        val (x, y, limitX, limitY) = position()
        info.isScrollable = limitX > 0f || limitY > 0f
        if (x < limitX) info.addAction(AccessibilityAction.ACTION_SCROLL_LEFT)
        if (x > -limitX) info.addAction(AccessibilityAction.ACTION_SCROLL_RIGHT)
        if (y < limitY) info.addAction(AccessibilityAction.ACTION_SCROLL_UP)
        if (y > -limitY) info.addAction(AccessibilityAction.ACTION_SCROLL_DOWN)
    }

    override fun performAccessibilityAction(host: View, action: Int, arguments: Bundle?): Boolean =
        performPan(host, action) ?: super.performAccessibilityAction(host, action, arguments)

    fun performPan(host: View, action: Int): Boolean? {
        if (host.width <= 0 || host.height <= 0) return null
        val before = position()
        when (action) {
            AccessibilityAction.ACTION_SCROLL_LEFT.id -> move(host.width * .75f, 0f)
            AccessibilityAction.ACTION_SCROLL_RIGHT.id -> move(-host.width * .75f, 0f)
            AccessibilityAction.ACTION_SCROLL_UP.id -> move(0f, host.height * .75f)
            AccessibilityAction.ACTION_SCROLL_DOWN.id -> move(0f, -host.height * .75f)
            else -> return null
        }
        val after = position()
        if (after.x == before.x && after.y == before.y) return false
        host.sendAccessibilityEvent(AccessibilityEvent.TYPE_VIEW_SCROLLED)
        return true
    }

    override fun onInitializeAccessibilityEvent(host: View, event: AccessibilityEvent) {
        super.onInitializeAccessibilityEvent(host, event)
        populateScrollEvent(event)
    }

    fun populateScrollEvent(event: AccessibilityEvent) {
        if (event.eventType == AccessibilityEvent.TYPE_VIEW_SCROLLED) {
            val offset = position()
            event.isScrollable = offset.canScroll
            event.scrollX = (offset.limitX - offset.x).roundToInt()
            event.scrollY = (offset.limitY - offset.y).roundToInt()
            event.maxScrollX = (2 * offset.limitX).roundToInt()
            event.maxScrollY = (2 * offset.limitY).roundToInt()
        }
    }
}
