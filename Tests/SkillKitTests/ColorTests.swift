import Testing
@testable import SkillKit

@Suite struct Colors {
    @Test func startsInOrder() {
        var book = ColorBook()
        book.include(["a", "b", "c"], colors: 9)
        #expect(book.numbers == ["a": 0, "b": 1, "c": 2])
    }

    @Test func othersKeepTheirColorWhenOneComesOrGoes() {
        var book = ColorBook()
        book.include(["b", "d"], colors: 9)
        book.include(["a", "b", "c", "d"], colors: 9)
        #expect(book.numbers == ["b": 0, "d": 1, "a": 2, "c": 3])
        book.include(["a", "c", "d"], colors: 9)
        #expect(book.numbers["a"] == 2 && book.numbers["c"] == 3 && book.numbers["d"] == 1)
        book.include(["a", "b", "c", "d"], colors: 9)
        #expect(book.numbers["b"] == 0)
    }

    @Test func sharesEvenlyWhenThereAreMoreSourcesThanColors() {
        var book = ColorBook()
        book.include(["a", "b", "c", "d", "e"], colors: 2)
        #expect(book.numbers == ["a": 0, "b": 1, "c": 0, "d": 1, "e": 0])
    }

    @Test func replacesANumberThatIsNoLongerAColor() {
        var book = ColorBook(["a": 12, "b": -1])
        book.include(["a", "b"], colors: 9)
        #expect(book.numbers == ["a": 0, "b": 1])
    }
}
