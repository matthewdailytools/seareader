package com.matthewdailytools.seareader

import org.junit.Assert.assertEquals
import org.junit.Test

class CollectionOrderTest {
    private fun book(id: String) = Book(id, id, "TXT", 0L, 0L, 0, false, "")

    @Test fun selectedBooksFollowTheVisibleShelfInsteadOfTapOrder() {
        val visible = listOf(book("C"), book("A"), book("B"), book("D"))
        val tapped = linkedSetOf("B", "hidden", "C", "A")
        val selection = CollectionOrder.selected(visible, tapped)
        assertEquals(listOf("C", "A", "B"), selection.toList())
        assertEquals(mapOf("C" to 0L, "A" to 1L, "B" to 2L), CollectionOrder.append(emptyMap(), selection))
    }

    @Test fun readdedBookFollowsSurvivingManualRanks() {
        val members = linkedMapOf<String, Long?>("C" to 0L, "A" to 1L, "B" to 2L)
        members.remove("C")
        val appended = CollectionOrder.append(members, setOf("C"))
        assertEquals(mapOf("C" to 3L), appended)
        members.putAll(appended)
        assertEquals(listOf("A", "B", "C"), members.entries.sortedBy { it.value }.map { it.key })
        assertEquals(emptyMap<String, Long>(), CollectionOrder.append(members, setOf("B", "C")))
    }

    @Test fun unrankedMembersRemainAheadOfNewBooksAndGapsDoNotChangeRanks() {
        val members = linkedMapOf("A" to 7L, "E" to null, "B" to 2L, "D" to null)
        val selected = linkedSetOf("F", "B", "E", "C")
        val appended = CollectionOrder.append(members, selected)
        assertEquals(mapOf("E" to 8L, "D" to 9L, "F" to 10L, "C" to 11L), appended)
        assertEquals(listOf("B", "A", "E", "D", "F", "C"),
            (members + appended).entries.sortedBy { it.value }.map { it.key })
    }

    @Test fun reselectingOnlyExistingBooksDoesNotPromoteUnrankedMembers() {
        val members = linkedMapOf("A" to null, "B" to 1L)
        assertEquals(emptyMap<String, Long>(), CollectionOrder.append(members, setOf("A", "B")))
        assertEquals(emptyMap<String, Long>(), CollectionOrder.append(members, emptySet()))
    }
}
