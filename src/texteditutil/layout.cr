require "../texteditutil"

module TextEditUtil
  # Maps the lines of a buffer to screen rows, and byte columns to screen
  # columns, wrapping long lines when asked.
  #
  # `#prepare` must run before the rows are read, and again after each edit.
  #
  # Lines can be left out, as for closed folds:
  #
  # ```
  # layout.hidden = [3...10]
  # layout.advance({2, 0}, 1) # => {10, 0}
  # ```
  class Layout
    # Lines whose rows are kept before the cache starts over.
    CACHED_LINES = 4096

    # One grapheme cluster. *symbol* stands in for a cluster that must not
    # reach the terminal as it is, such as an escape character.
    record Cell, byte : Int32, size : Int32, col : Int32, width : Int32, symbol : Char? = nil

    # The cells from *first* up to *last* of a line.
    record Row, cells : Array(Cell), first : Int32, last : Int32 do
      # Yields each cell of the row.
      def each(& : Cell ->) : Nil
        (first...last).each { |index| yield cells[index] }
      end

      # Returns the screen column of the line where the row starts.
      def col : Int32
        cells[first].col
      end

      # Returns the byte column where the row starts.
      def begin_byte : Int32
        cells[first].byte
      end

      # Returns the cell covering *col*, or the last one when the row is shorter.
      def cell_at(col : Int32) : Cell
        index = (first...last).bsearch { |i| cells[i].col + cells[i].width > col }
        cells[index || last - 1]
      end

      # Returns the index in `cells` of the cell that holds *byte*, or of the
      # row's last cell when *byte* lies behind it.
      def cell_index(byte : Int32) : Int32
        (first...last).bsearch { |index| cells[index].byte + cells[index].size > byte } || last - 1
      end
    end

    # A line and one of its rows.
    alias Place = {Int32, Int32}

    @key : {UInt64, Int32, Bool, Int32}?
    @width = 1
    @wrap = true
    @tabstop = 8

    # Returns the lines left out, as sorted exclusive ranges that do not touch.
    getter hidden = [] of Range(Int32, Int32)

    # Lays out the lines of *buffer*.
    def initialize(@buffer : Buffer)
      @rows = {} of Int32 => Array(Row)
    end

    # Sets how lines are laid out: rows of *width* columns, wrapped when
    # *wrap*, with tab stops every *tabstop* columns.
    def prepare(width : Int32, wrap : Bool, tabstop : Int32) : Nil
      key = {@buffer.timestamp.to_u64, width, wrap, tabstop}
      return if key == @key

      @key = key
      @width = Math.max(width, 1)
      @wrap = wrap
      @tabstop = Math.max(tabstop, 1)
      @rows.clear
    end

    def line_count : Int32
      @buffer.line_count.to_i
    end

    # Leaves out the lines of *ranges*, which may overlap and come in any order. The first line always shows.
    #
    # The ranges do not follow edits: set them again after one that moves lines.
    def hidden=(ranges : Enumerable(Range(Int32, Int32))) : Enumerable(Range(Int32, Int32))
      sorted = ranges.compact_map do |range|
        first = Math.max(range.begin, 1)
        stop = range.excludes_end? ? range.end : range.end + 1
        first...stop if stop > first
      end
      sorted.sort_by!(&.begin)
      merged = [] of Range(Int32, Int32)
      sorted.each do |range|
        if (last = merged.last?) && range.begin <= last.end
          merged[-1] = last.begin...Math.max(last.end, range.end)
        else
          merged << range
        end
      end
      @hidden = merged
      ranges
    end

    # Returns whether *line* is left out.
    def hidden?(line : Int32) : Bool
      !hidden_around(line).nil?
    end

    # Returns *line*, or the last line shown before it when it is left out.
    def shown_line(line : Int32) : Int32
      hidden_around(line).try { |range| range.begin - 1 } || line
    end

    # Returns the line shown after *line*, or nil when it is the last one.
    def line_after(line : Int32) : Int32?
      line += 1
      line = hidden_around(line).try(&.end) || line
      line if line < line_count
    end

    # Returns the line shown before *line*, or nil when it is the first one.
    def line_before(line : Int32) : Int32?
      shown_line(line - 1) if line > 0
    end

    private def hidden_around(line : Int32) : Range(Int32, Int32)?
      return if @hidden.empty?
      range = @hidden.bsearch { |hidden| hidden.end > line }
      range if range && range.begin <= line
    end

    # Returns the rows of *line*, counted from 0.
    def rows(line : Int32) : Array(Row)
      @rows[line]? || begin
        @rows.clear if @rows.size >= CACHED_LINES
        bytes = @buffer[line].to_slice
        @rows[line] = split(cells(bytes), bytes)
      end
    end

    # Returns the row at *place*.
    def row(place : Place) : Row
      rows(place[0])[place[1]]
    end

    # Returns the place that shows *coord*, or the start of the last line shown before it when its line is left out.
    def place(coord : Coord) : Place
      line = coord.line.to_i
      shown = shown_line(line)
      return {shown, 0} unless shown == line
      byte = coord.column.to_i
      {line, rows(line).rindex { |row| row.begin_byte <= byte } || 0}
    end

    # Returns the place *count* rows below *place*, or above for a negative count,
    # held within the buffer. Lines left out do not count.
    def advance(place : Place, count : Int32) : Place
      line, row = place
      row += count
      while row < 0 && (before = line_before(line))
        line = before
        row += rows(line).size
      end
      while row >= (size = rows(line).size) && (after = line_after(line))
        row -= size
        line = after
      end
      {line, row.clamp(0, rows(line).size - 1)}
    end

    # Returns *place* held within the lines that show.
    def clamp(place : Place) : Place
      line = place[0].clamp(0, line_count - 1)
      shown = shown_line(line)
      return {shown, 0} unless shown == line
      {line, place[1].clamp(0, rows(line).size - 1)}
    end

    private def cells(bytes : Bytes) : Array(Cell)
      cells = [] of Cell
      col = 0
      Unicode.each_cluster(bytes) do |start, size, width|
        cell = cell(bytes[start.to_i, size.to_i], start.to_i, col, width.to_i)
        cells << cell
        col += cell.width
      end
      cells << Cell.new(0, 0, 0, 1) if cells.empty?
      cells
    end

    private def cell(cluster : Bytes, start : Int32, col : Int32, width : Int32) : Cell
      size = cluster.size
      first = cluster[0]
      case
      when first == 0x09
        Cell.new(start, size, col, @tabstop - col % @tabstop, ' ')
      when first == 0x0a
        Cell.new(start, size, col, 1, ' ')
      when first == 0x7f
        Cell.new(start, size, col, 1, '\u2421')
      when first < 0x20
        Cell.new(start, size, col, 1, '\u2400' + first)
      when size == 1 && first < 0x80
        Cell.new(start, size, col, 1)
      when width < 1 || (first == 0xc2 && size > 1 && cluster[1] < 0xa0) || !String.new(cluster).valid_encoding?
        Cell.new(start, size, col, 1, '\uFFFD')
      else
        Cell.new(start, size, col, width)
      end
    end

    # Breaks after blanks where it can. The line's newline never starts a
    # row of its own: whoever draws keeps a spare column for it.
    private def split(cells : Array(Cell), bytes : Bytes) : Array(Row)
      return [Row.new(cells, 0, cells.size)] unless @wrap

      rows = [] of Row
      first = blank = index = 0
      while index < cells.size
        cell = cells[index]
        newline = bytes[cell.byte]? == 0x0a
        if index > first && !newline && cell.col + cell.width - cells[first].col > @width
          stop = blank > first ? blank : index
          rows << Row.new(cells, first, stop)
          first = stop
          next
        end
        index += 1
        blank = index if bytes[cell.byte]?.in?(0x20_u8, 0x09_u8)
      end
      rows << Row.new(cells, first, cells.size)
    end
  end
end
