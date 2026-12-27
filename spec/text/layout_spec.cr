require "../spec_helper"
require "../../src/texteditutil/layout"

private def layout(text : String, width : Int32 = 80, wrap : Bool = true, tabstop : Int32 = 8) : Layout
  layout = Layout.new(Buffer.new(text))
  layout.prepare(width, wrap, tabstop)
  layout
end

# Returns the first and last screen column of each row of *line*.
private def spans(layout : Layout, line : Int32 = 0) : Array({Int32, Int32})
  layout.rows(line).map do |row|
    last = row.cells[row.last - 1]
    {row.col, last.col + last.width - 1}
  end
end

describe Layout do
  it "gives a line that fits one row" do
    spans(layout("hello\n")).should eq([{0, 5}])
  end

  it "breaks after blanks where it can" do
    spans(layout("one two three\n", 8)).should eq([{0, 7}, {8, 13}])
    spans(layout("abcdefghij\n", 4)).should eq([{0, 3}, {4, 7}, {8, 10}])
  end

  it "never gives the newline a row of its own" do
    layout("abcd\n", 4).rows(0).size.should eq(1)
  end

  it "keeps lines whole without wrapping" do
    layout("one two three\n", 4, wrap: false).rows(0).size.should eq(1)
  end

  it "expands tabs to the tab stop" do
    cells = layout("a\tb\n", tabstop: 4).rows(0)[0].cells
    cells.map { |cell| {cell.col, cell.width} }.should eq([{0, 1}, {1, 3}, {4, 1}, {5, 1}])
  end

  it "keeps clusters whole and gives wide ones two columns" do
    cells = layout("日e\u0301x\n").rows(0)[0].cells
    cells.map { |cell| {cell.byte, cell.size, cell.width} }.should eq([{0, 3, 2}, {3, 3, 1}, {6, 1, 1}, {7, 1, 1}])
  end

  it "stands in for characters that must not reach the terminal" do
    cells = layout("\e\x7f\u{85}\xff\n").rows(0)[0].cells
    cells.first(4).map(&.symbol).should eq(['\u241b', '\u2421', '\uFFFD', '\uFFFD'])
  end

  it "finds the row of a coordinate" do
    layout = layout("x\none two three\n", 8)
    layout.place(Coord.new(1, 7)).should eq({1, 0})
    layout.place(Coord.new(1, 8)).should eq({1, 1})
    layout.row({1, 1}).begin_byte.should eq(8)
  end

  it "moves over rows within the buffer" do
    layout = layout("x\none two three\ny\n", 8)
    layout.advance({0, 0}, 2).should eq({1, 1})
    layout.advance({1, 1}, 1).should eq({2, 0})
    layout.advance({2, 0}, -2).should eq({1, 0})
    layout.advance({0, 0}, -5).should eq({0, 0})
    layout.advance({0, 0}, 50).should eq({2, 0})
    layout.clamp({9, 9}).should eq({2, 0})
  end

  it "finds the cell under a column and a byte" do
    row = layout("a\tb\n").rows(0)[0]
    row.cell_at(5).byte.should eq(1)
    row.cell_at(99).byte.should eq(3)
    row.cell_index(2).should eq(2)
    row.cell_index(99).should eq(3)
  end

  it "lays out again after an edit or a new width" do
    buffer = Buffer.new("one two three\n")
    layout = Layout.new(buffer)
    layout.prepare(80, true, 8)
    layout.rows(0).size.should eq(1)
    layout.prepare(8, true, 8)
    layout.rows(0).size.should eq(2)
    buffer.insert(Coord.new(0, 0), "zero ")
    layout.prepare(8, true, 8)
    layout.rows(0).size.should eq(3)
  end

  describe "with hidden lines" do
    it "merges ranges and keeps the first line" do
      layout = layout("a\n" * 20)
      layout.hidden = [8...10, 3..5, 4...8, 0...2, 15...15]
      layout.hidden.should eq([1...2, 3...10])
      layout.hidden?(2).should be_false
      layout.hidden?(9).should be_true
      layout.hidden?(10).should be_false
    end

    it "moves over them" do
      layout = layout("a\none two three\nx\ny\nb\n", 8)
      layout.hidden = [2...4]
      layout.advance({1, 1}, 1).should eq({4, 0})
      layout.advance({4, 0}, -1).should eq({1, 1})
      layout.advance({4, 0}, -3).should eq({0, 0})
      layout.line_after(1).should eq(4)
      layout.line_before(4).should eq(1)
      layout.line_after(4).should be_nil
      layout.line_before(0).should be_nil
    end

    it "stops before those at the end" do
      layout = layout("a\nb\nc\n")
      layout.hidden = [1...9]
      layout.advance({0, 0}, 5).should eq({0, 0})
      layout.line_after(0).should be_nil
    end

    it "shows the line before in their place" do
      layout = layout("a\nb\nc\nd\n")
      layout.hidden = [2...4]
      layout.place(Coord.new(3, 0)).should eq({1, 0})
      layout.clamp({3, 0}).should eq({1, 0})
      layout.hidden = [] of Range(Int32, Int32)
      layout.place(Coord.new(3, 0)).should eq({3, 0})
    end
  end
end
