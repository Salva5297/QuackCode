import XCTest
@testable import QuackCodeCore

/// Markdown in answers and in the preview: one block per line of meaning, with
/// no libraries.
final class MarkdownBlockTests: XCTestCase {
    func testHeadings() {
        let blocks = MarkdownBlock.parse("# Uno\n\n### Tres\n\n####### Siete")
        XCTAssertEqual(blocks, [
            .heading(1, "Uno"),
            .heading(3, "Tres"),
            .paragraph("####### Siete")
        ])
    }

    func testBulletsWithIndent() {
        let blocks = MarkdownBlock.parse("- uno\n  - dentro\n* otro")
        XCTAssertEqual(blocks, [
            .bullet(0, "uno"),
            .bullet(1, "dentro"),
            .bullet(0, "otro")
        ])
    }

    func testNumberedList() {
        let blocks = MarkdownBlock.parse("1. primero\n2. segundo")
        XCTAssertEqual(blocks, [
            .numbered(0, "1.", "primero"),
            .numbered(0, "2.", "segundo")
        ])
    }

    func testCodeFenceKeepsItsLinesAndLanguage() {
        let blocks = MarkdownBlock.parse("""
        Antes

        ```swift
        let x = 1
          let y = 2
        ```
        """)
        XCTAssertEqual(blocks, [
            .paragraph("Antes"),
            .code("swift", "let x = 1\n  let y = 2")
        ])
    }

    func testQuoteAndRule() {
        let blocks = MarkdownBlock.parse("> cita\n---")
        XCTAssertEqual(blocks, [.quote("cita"), .rule])
    }

    func testParagraphsJoinLinesAndSplitOnBlankOnes() {
        let blocks = MarkdownBlock.parse("una línea\notra línea\n\ny un párrafo")
        XCTAssertEqual(blocks, [
            .paragraph("una línea otra línea"),
            .paragraph("y un párrafo")
        ])
    }

    func testAnAnswerWithListsAndCode() {
        let answer = """
        Hecho. Esto es lo que cambié:

        - `Package.swift`: el paquete compila el modelo nuevo
        - `ChatPane.swift`: la barra del turno

        ```sh
        swift test
        ```
        """
        let blocks = MarkdownBlock.parse(answer)
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks.first, .paragraph("Hecho. Esto es lo que cambié:"))
        XCTAssertEqual(blocks[1], .bullet(0, "`Package.swift`: el paquete compila el modelo nuevo"))
        XCTAssertEqual(blocks.last, .code("sh", "swift test"))
    }

    func testEmptyTextHasNoBlocks() {
        XCTAssertTrue(MarkdownBlock.parse("").isEmpty)
        XCTAssertTrue(MarkdownBlock.parse("\n\n").isEmpty)
    }

    func testTableKeepsHeaderAlignmentsAndRows() {
        let blocks = MarkdownBlock.parse("""
        Antes

        | Nombre | Estado | Nota |
        | :--- | :---: | ---: |
        | Uno | listo | 10 |
        | Dos | `a | b` | 20 |
        """)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[1], .table(MarkdownTable(
            header: ["Nombre", "Estado", "Nota"],
            alignments: [.leading, .center, .trailing],
            rows: [
                ["Uno", "listo", "10"],
                ["Dos", "`a | b`", "20"]
            ]
        )))
    }

    func testTableWithoutOuterPipesAndEscapedPipe() {
        let blocks = MarkdownBlock.parse("""
        a | b
        --- | ---
        x \\| y | z
        """)
        XCTAssertEqual(blocks, [.table(MarkdownTable(
            header: ["a", "b"],
            alignments: [.leading, .leading],
            rows: [["x | y", "z"]]
        ))])
    }

    func testTableRowsAreTrimmedAndPaddedToTheHeader() {
        let blocks = MarkdownBlock.parse("""
        | a | b | c |
        | --- | --- | --- |
        | 1 | 2 | 3 | 4 |
        | 5 |
        """)
        XCTAssertEqual(blocks, [.table(MarkdownTable(
            header: ["a", "b", "c"],
            alignments: [.leading, .leading, .leading],
            rows: [
                ["1", "2", "3"],
                ["5", "", ""]
            ]
        ))])
    }

    func testPipesWithoutDelimiterRowStayAParagraph() {
        let blocks = MarkdownBlock.parse("a | b\nc | d")
        XCTAssertEqual(blocks, [.paragraph("a | b c | d")])
    }

    func testTableEndsAtBlankLineAndAllowsLaterBlocks() {
        let blocks = MarkdownBlock.parse("""
        | a | b |
        | --- | --- |
        | 1 | 2 |

        Después
        """)
        XCTAssertEqual(blocks, [
            .table(MarkdownTable(
                header: ["a", "b"],
                alignments: [.leading, .leading],
                rows: [["1", "2"]]
            )),
            .paragraph("Después")
        ])
    }

    func testTaskListItems() {
        let blocks = MarkdownBlock.parse("- [ ] pendiente\n- [x] hecho\n- [X] también")
        XCTAssertEqual(blocks, [
            .taskItem(0, false, "pendiente"),
            .taskItem(0, true, "hecho"),
            .taskItem(0, true, "también")
        ])
    }

    func testLongerFenceKeepsInnerFence() {
        let blocks = MarkdownBlock.parse("""
        ````md
        ```swift
        let x = 1
        ```
        ````
        """)
        XCTAssertEqual(blocks, [
            .code("md", "```swift\nlet x = 1\n```")
        ])
    }

    func testFenceLanguageTakesTheFirstWord() {
        let blocks = MarkdownBlock.parse("```swift title=\"Demo\"\nlet x = 1\n```")
        XCTAssertEqual(blocks, [.code("swift", "let x = 1")])
    }

    func testConsecutiveQuoteLinesMerge() {
        let blocks = MarkdownBlock.parse("> uno\n> dos\n> tres")
        XCTAssertEqual(blocks, [.quote("uno\ndos\ntres")])
    }

    func testIndentedContinuationJoinsTheListItem() {
        let blocks = MarkdownBlock.parse("- uno\n  sigue aquí\n1. paso\n   con detalle")
        XCTAssertEqual(blocks, [
            .bullet(0, "uno sigue aquí"),
            .numbered(0, "1.", "paso con detalle")
        ])
    }

    func testHardBreakInsideParagraph() {
        let blocks = MarkdownBlock.parse("uno  \ndos\\\ntres")
        XCTAssertEqual(blocks, [.paragraph("uno\ndos\ntres")])
    }
}

final class MarkdownBlockCacheTests: XCTestCase {
    func testCacheReturnsStoredBlocksAndRefreshesTheirOrder() {
        let cache = MarkdownBlockCache(limit: 2)
        let one = [MarkdownBlock.paragraph("uno")]
        let two = [MarkdownBlock.paragraph("dos")]
        let three = [MarkdownBlock.paragraph("tres")]

        cache.store(one, for: "uno")
        cache.store(two, for: "dos")
        XCTAssertEqual(cache.blocks(for: "uno"), one)
        cache.store(three, for: "tres")

        XCTAssertEqual(cache.blocks(for: "uno"), one)
        XCTAssertEqual(cache.blocks(for: "tres"), three)
        XCTAssertNil(cache.blocks(for: "dos"))

        cache.removeAll()
        XCTAssertNil(cache.blocks(for: "uno"))
    }

    func testCacheIgnoresEmptyText() {
        let cache = MarkdownBlockCache(limit: 2)
        cache.store([.rule], for: "")
        XCTAssertNil(cache.blocks(for: ""))
    }
}
