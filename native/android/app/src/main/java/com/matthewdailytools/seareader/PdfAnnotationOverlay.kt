package com.matthewdailytools.seareader

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.os.Bundle
import android.view.View
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import androidx.core.view.accessibility.AccessibilityNodeProviderCompat
import androidx.customview.widget.ExploreByTouchHelper
import kotlin.math.roundToInt

internal class PdfAnnotationOverlay(
    private val page: FixedPageView,
    private val pan: FixedPagePanAccessibility,
    paper: Int,
    ink: Int,
    private val open: (PdfHighlight) -> Boolean,
) : ExploreByTouchHelper(page) {
    private data class Target(val id: Int, val mark: PdfHighlight, val text: List<RectF>,
                              val badge: RectF?, val badgeTouch: RectF?)

    private val density = page.resources.displayMetrics.density
    private val badgeSize = 20 * density
    private val gap = 5 * density
    private val badgeTouchSize = 48 * density
    private val badgeFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = paper }
    private val badgeStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = ink
        strokeWidth = density
        style = Paint.Style.STROKE
    }
    private val icon = checkNotNull(page.context.getDrawable(R.drawable.ic_pdf_note)).mutate().apply { setTint(ink) }
    private val ids = mutableMapOf<List<RectF>, Int>()
    private var nextId = 1
    private var marks = emptyList<PdfHighlight>()
    private var targets = emptyList<Target>()
    private val searchableProvider by lazy {
        val delegate = checkNotNull(super.getAccessibilityNodeProvider(page))
        object : AccessibilityNodeProviderCompat() {
            override fun createAccessibilityNodeInfo(virtualViewId: Int) = delegate.createAccessibilityNodeInfo(virtualViewId)

            override fun performAction(virtualViewId: Int, action: Int, arguments: Bundle?) =
                delegate.performAction(virtualViewId, action, arguments)

            override fun findFocus(focus: Int) = delegate.findFocus(focus)

            override fun addExtraDataToAccessibilityNodeInfo(
                virtualViewId: Int, info: AccessibilityNodeInfoCompat, extraDataKey: String, arguments: Bundle?
            ) = delegate.addExtraDataToAccessibilityNodeInfo(virtualViewId, info, extraDataKey, arguments)

            override fun findAccessibilityNodeInfosByText(text: String, virtualViewId: Int): List<AccessibilityNodeInfoCompat> {
                val searchIds = if (virtualViewId == HOST_ID) mutableListOf(HOST_ID).also(::getVisibleVirtualViews)
                    else listOf(virtualViewId)
                return searchIds.mapNotNull(delegate::createAccessibilityNodeInfo).filter { node ->
                    node.isVisibleToUser && (node.text?.contains(text, ignoreCase = true) == true ||
                        node.contentDescription?.contains(text, ignoreCase = true) == true)
                }
            }
        }
    }

    // The page label and its zoom/pan actions must remain searchable when this leaf has virtual note buttons.
    override fun getAccessibilityNodeProvider(host: View): AccessibilityNodeProviderCompat = searchableProvider

    fun setMarks(value: List<PdfHighlight>) {
        // Painting may change while a note remains at the same source selection.
        val kept = value.mapTo(mutableSetOf(), PdfHighlight::bounds)
        val focused = getAccessibilityFocusedVirtualViewId()
        if (ids.any { (bounds, id) -> id == focused && bounds !in kept }) {
            searchableProvider.performAction(focused, AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS, null)
        }
        val keyboard = getKeyboardFocusedVirtualViewId()
        if (ids.any { (bounds, id) -> id == keyboard && bounds !in kept }) clearKeyboardFocusForVirtualView(keyboard)
        ids.keys.retainAll(kept)
        marks = value
    }

    fun updateGeometry(transform: Matrix, imageWidth: Int, imageHeight: Int) {
        if (marks.isEmpty() && targets.isEmpty()) return
        val pageBounds = RectF(0f, 0f, imageWidth.toFloat(), imageHeight.toFloat())
        transform.mapRect(pageBounds)
        val viewport = RectF(0f, 0f, page.width.toFloat(), page.height.toFloat())
        val visible = viewport.intersect(pageBounds)
        val mapped = marks.map { mark ->
            mark.bounds.mapNotNull { unit ->
                val region = RectF(unit.left * imageWidth, unit.top * imageHeight,
                    unit.right * imageWidth, unit.bottom * imageHeight)
                transform.mapRect(region)
                region.takeIf { visible && it.intersect(viewport) }
            }
        }
        val occupied = mapped.flatten().toMutableList()
        val next = marks.mapIndexedNotNull { index, mark ->
            val text = mapped[index]
            val anchor = text.firstOrNull() ?: return@mapIndexedNotNull null
            val badge = if (mark.note.isBlank()) null else findBadge(anchor, viewport, pageBounds, occupied)
            if (badge != null) occupied += badge
            val touch = badge?.let { touchBounds(it, viewport) }
            Target(ids.getOrPut(mark.bounds) { nextId++ }, mark, text, badge, touch)
        }
        if (targets != next) {
            targets = next
            invalidateRoot()
        }
    }

    private fun touchBounds(badge: RectF, viewport: RectF): RectF {
        val width = minOf(badgeTouchSize, viewport.width())
        val height = minOf(badgeTouchSize, viewport.height())
        val x = (badge.centerX() - width / 2).coerceIn(viewport.left, (viewport.right - width).coerceAtLeast(viewport.left))
        val y = (badge.centerY() - height / 2).coerceIn(viewport.top, (viewport.bottom - height).coerceAtLeast(viewport.top))
        return RectF(x, y, x + width, y + height)
    }

    private fun findBadge(anchor: RectF, viewport: RectF, pageBounds: RectF, occupied: List<RectF>): RectF? {
        val half = badgeSize / 2f
        val centerY = (anchor.centerY() - half).coerceAtLeast(viewport.top)
        val positions = listOf(
            pageBounds.right - badgeSize - gap to centerY, pageBounds.left + gap to centerY,
        )
        return positions.firstNotNullOfOrNull { (x, y) ->
            RectF(x, y, x + badgeSize, y + badgeSize).takeIf { candidate ->
                viewport.contains(candidate) && occupied.none { RectF.intersects(it, candidate) }
            }
        }
    }

    fun draw(canvas: Canvas) {
        val radius = 5 * density
        val inset = 3 * density
        for (target in targets) {
            val badge = target.badge ?: continue
            canvas.drawRoundRect(badge, radius, radius, badgeFill)
            canvas.drawRoundRect(badge, radius, radius, badgeStroke)
            icon.setBounds((badge.left + inset).roundToInt(), (badge.top + inset).roundToInt(),
                (badge.right - inset).roundToInt(), (badge.bottom - inset).roundToInt())
            icon.draw(canvas)
        }
    }

    fun hit(x: Float, y: Float): Int =
        (targets.firstOrNull { it.badge?.contains(x, y) == true }
            ?: targets.firstOrNull { it.text.any { bounds -> bounds.contains(x, y) } }
            ?: targets.firstOrNull { it.badgeTouch?.contains(x, y) == true })?.id ?: INVALID_ID

    fun open(id: Int): Boolean = targets.firstOrNull { it.id == id }?.let { open(it.mark) } ?: false

    override fun getVirtualViewAt(x: Float, y: Float) = hit(x, y)

    override fun getVisibleVirtualViews(ids: MutableList<Int>) {
        for (target in targets) if (visibleBounds(target) != null) ids += target.id
    }

    override fun onPopulateNodeForVirtualView(id: Int, node: AccessibilityNodeInfoCompat) {
        val target = targets.firstOrNull { it.id == id }
        val resource = if (target?.mark?.note.isNullOrBlank()) R.string.pdf_open_highlight else R.string.pdf_open_note
        val excerpt = target?.mark?.let { it.quote.ifBlank { it.note }.take(100) }.orEmpty()
        node.contentDescription = page.context.getString(resource, excerpt)
        node.className = "android.widget.Button"
        val bounds = target?.let(::visibleBounds)
        node.setBoundsInParent(bounds ?: Rect())
        node.isClickable = bounds != null
        node.isEnabled = bounds != null
        node.isFocusable = bounds != null
        if (bounds != null) node.addAction(AccessibilityNodeInfoCompat.ACTION_CLICK)
    }

    private fun visibleBounds(target: Target): Rect? {
        val visible = Rect()
        if (!page.getLocalVisibleRect(visible)) return null
        return (listOfNotNull(target.badgeTouch) + target.text).firstNotNullOfOrNull { source ->
            Rect().apply { source.roundOut(this) }.takeIf { it.intersect(visible) }
        }
    }

    override fun onPerformActionForVirtualView(id: Int, action: Int, arguments: Bundle?): Boolean =
        action == AccessibilityNodeInfoCompat.ACTION_CLICK &&
            targets.any { it.id == id && visibleBounds(it) != null } && open(id)

    override fun onPopulateNodeForHost(node: AccessibilityNodeInfoCompat) = pan.populateScrollActions(node.unwrap())

    override fun onPopulateEventForHost(event: AccessibilityEvent) = pan.populateScrollEvent(event)

    override fun performAccessibilityAction(host: View, action: Int, arguments: Bundle?): Boolean =
        pan.performPan(host, action) ?: super.performAccessibilityAction(host, action, arguments)
}
