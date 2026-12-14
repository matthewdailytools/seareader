package com.matthewdailytools.seareader

internal object CollectionOrder {
    /** Preserve the order in the current grid, list or series, independent of tap order. */
    fun selected(visible: List<Book>, selection: Set<String>): Set<String> =
        visible.mapNotNullTo(linkedSetOf()) { it.id.takeIf(selection::contains) }

    /** Members are in import order. A null rank means the member has never been manually ranked. */
    fun append(members: Map<String, Long?>, selection: Set<String>): Map<String, Long> {
        val additions = selection - members.keys
        if (additions.isEmpty()) return emptyMap()
        var rank = members.values.filterNotNull().maxOrNull() ?: -1L
        return buildMap {
            // Freeze the previously visible tail before appending books that may have been imported earlier.
            for ((id, existing) in members) if (existing == null) put(id, ++rank)
            for (id in additions) put(id, ++rank)
        }
    }
}
