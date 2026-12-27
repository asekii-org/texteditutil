require "../spec_helper"
require "../../src/texteditutil/keys"

private enum Extra
  Quit
end

private def entries : Array(Keys::Entry(Extra))
  Keys.moves(Extra) + Keys.selects(Extra) + Keys.searches(Extra)
end

private def view_of(text : String) : View
  editor = Editor.new
  editor.open_view(editor.buffers.create("keys", text))
end

# Runs *key*, with *typed* as the character or the regex it asks for.
private def press(view : View, key : String, count : Int32 = 0, typed : String = "") : Nil
  entry = entries.find!(&.keys.includes?(key))
  case effect = entry.effect
  in Keys::CharAct
    view.run(effect.call(count, typed[0]) || raise "no action for #{typed}")
  in Keys::Act then view.run(effect.call(count))
  in Keys::Ask then view.run(effect.action(typed, count))
  in Extra     then raise "not a shared key"
  end
end

describe Keys do
  it "names each key once" do
    keys = entries.flat_map(&.keys)
    keys.uniq.size.should eq(keys.size)
  end

  it "gives labels and help together" do
    entries.each { |entry| entry.label.empty?.should eq(entry.help.empty?) }
  end

  it "moves and extends by the count" do
    view = view_of("one two three\n")
    press(view, "l", 3)
    view.selections.describe.should eq("1.4,1.4")
    press(view, "L", 2)
    view.selections.describe.should eq("1.4,1.6")
  end

  it "takes a character for objects, surroundings and jumps to one" do
    view = view_of("one (two three)\n")
    press(view, "f", typed: "t")
    view.selections.contents.should eq(["one (t"])
    press(view, "alt+i", typed: "b")
    view.selections.contents.should eq(["two three"])
    press(view, "alt+i", typed: "w")
    view.selections.contents.should eq(["three"])
  end

  it "gives no action for a character that names no object" do
    Keys.object(true).call(1, 'X').should be_nil
  end

  it "asks for a regex, and takes the last one when empty" do
    view = view_of("one two one two\n")
    press(view, "/", typed: "two")
    view.selections.describe.should eq("1.5,1.7")
    press(view, "/")
    view.selections.describe.should eq("1.13,1.15")
    press(view, "%")
    press(view, "s", typed: "one")
    view.selections.contents.should eq(["one", "one"])
  end

  it "raises for a regex that does not compile and for a jump" do
    expect_raises(PatternError) { Keys::Ask::SearchForward.action("(", 1) }
    expect_raises(ArgumentError) { Keys::Ask::Goto.action("x", 1) }
  end
end
