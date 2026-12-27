module TextEditUtil
  class Syntax
    # Returns the lines of the nodes captured as `@fold` by the folds
    # queries of every layer, as exclusive ranges sorted by first line
    # (outer folds first), each spanning several lines.
    #
    # Without a folds query, the root layer's multi-line named nodes fold,
    # except those that are only a list of others, such as the statements in
    # a body.
    #
    # A node ending at the start of a line does not fold that line. Raises
    # `TreeSitter::QueryError` when a folds query does not compile.
    def folds : Array(Range(LineCount, LineCount))
      (@folds ||= find_folds).dup
    end

    @folds : Array(Range(LineCount, LineCount))? = nil

    private def find_folds : Array(Range(LineCount, LineCount))
      folds = Set(Range(LineCount, LineCount)).new
      each_layer do |layer|
        tree = layer.tree
        rows = if query = layer.language.query(:folds)
                 TreeSitter::Folds.rows(query.query.query, tree.tree.root, tree.source)
               elsif layer.depth.zero?
                 multi_line_nodes(tree.tree.root)
               else
                 next
               end
        rows.each do |rows|
          folds << (LineCount.new(rows.begin)...LineCount.new(rows.end + 1))
        end
      end
      folds.to_a.sort! { |a, b| {a.begin, b.end} <=> {b.begin, a.end} }
    end

    private def multi_line_nodes(root : TreeSitter::Node) : Array(Range(Int32, Int32))
      rows = [] of Range(Int32, Int32)
      stack = [root]
      while node = stack.pop?
        node.each_named_child do |child|
          stop = child.end_point
          first, last = child.start_point.row, stop.column.zero? ? stop.row - 1 : stop.row
          next unless last > first
          rows << (first..last) unless list?(child)
          stack << child
        end
      end
      rows
    end

    # Whether *node* starts with a child and has another one that starts below the end of the one before it. A call
    # with a block starts with a child too, but its block starts on the same line.
    private def list?(node : TreeSitter::Node) : Bool
      previous = nil
      node.each_named_child do |child|
        if previous
          return true if child.start_point.row > previous.end_point.row
        elsif child.start_point != node.start_point
          return false
        end
        previous = child
      end
      false
    end
  end
end
