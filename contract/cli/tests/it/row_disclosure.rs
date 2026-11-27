//! LLP 1084.000 D1, D5: a row's disclosure is the literal forward chevron a
//! list's row owns, marked once by Contract (`rowDisclosure`) with its own mode
//! and drawn as the portable role.

use crate::source::{boxed, NoData, Source};
use exact_kernel::{Kernel, Offer, PropId};
use exact_runner::Runner;

fn boot(source: &str) -> Runner<Source> {
    let plan = contract::bake(
        contract::compile(source).unwrap_or_else(|e| panic!("{e}")),
        boxed(NoData),
    )
    .unwrap();
    let mut r = Runner::boot(
        plan,
        boxed(NoData),
        Kernel::with_monospace(),
        Default::default(),
        "/",
    )
    .unwrap();
    let k = r.kernel_mut();
    let root = k.node_by_key(k.find_by_test_id("root")[0]).unwrap().id;
    k.compute_layout(root, Offer::definite(402.0, 874.0))
        .unwrap();
    r
}

fn id(r: &Runner<Source>, test_id: &str) -> u32 {
    let k = r.kernel();
    k.node_by_key(k.find_by_test_id(test_id)[0]).unwrap().id
}

/// The mark on the image `test_id` names, and its source.
fn mark(r: &Runner<Source>, test_id: &str) -> (Option<String>, Option<String>) {
    let node = r.kernel().node(id(r, test_id)).unwrap();
    (
        node.props.str(PropId::RowDisclosure).map(str::to_owned),
        node.props.str(PropId::ImageSource).map(str::to_owned),
    )
}

fn semantic(r: &Runner<Source>, test_id: &str) {
    assert_eq!(
        mark(r, test_id),
        (
            Some("semantic".into()),
            Some("symbol:forward-chevron".into())
        ),
        "{test_id}"
    );
}

fn artwork(r: &Runner<Source>, test_id: &str) {
    assert_eq!(mark(r, test_id).0, None, "{test_id} is artwork");
}

/// Each row's chevron is marked, whatever the row's root, through boxes and
/// every kind of branch, in whichever arm shows and in each repeated
/// instance; a `sf/` spelling is drawn as the portable role.
#[test]
fn every_chevron_a_row_owns_is_marked_through_its_boxes_and_branches() {
    for on in [true, false] {
        let source = format!(
            r#"component App
  state on = {on}
  state picked = {picked}
  action pick
    picked = some("x")
  view
    column testId="root"
      list
        link href="/a"
          text "A"
          image "symbol:forward-chevron" testId="link-row"
        row
          text "Wrapped"
          column
            image "symbol:sf/chevron.right" testId="wrapped"
        row
          text "Branch"
          if on
            image "symbol:forward-chevron" testId="then"
          else
            image "symbol:forward-chevron" disclosure="always" testId="else"
        row
          text "Match"
          match picked
            case some(p)
              image "symbol:sf/chevron.forward" testId="some"
            case none
              image "symbol:forward-chevron" testId="none"
        row
          text "Each"
          for x in ["one", "two"] key=x
            image "symbol:forward-chevron" testId=`each-${{x}}`
        image "symbol:forward-chevron" testId="bare-row"
"#,
            picked = if on { r#"some("b")"# } else { "none" }
        );
        let r = boot(&source);
        for site in ["link-row", "wrapped", "each-one", "each-two", "bare-row"] {
            semantic(&r, site);
        }
        if on {
            semantic(&r, "then");
            semantic(&r, "some");
        } else {
            assert_eq!(
                mark(&r, "else"),
                (Some("always".into()), Some("symbol:forward-chevron".into()))
            );
            semantic(&r, "none");
        }
    }
}

/// A component's row is a row: `ListRow`'s `button`, its chevron in an `if`.
#[test]
fn a_components_row_marks_its_conditional_chevron() {
    let r = boot(
        r#"component App
  view
    column testId="root"
      list
        Row(title="One", accessory="chevron")
        Row(title="Two", accessory="none")

component Row
  props
    title: string
    accessory: string
  view
    button testId=`row-${title}`
      text title
      if accessory == "chevron"
        image "symbol:forward-chevron" testId=`chevron-${title}`
"#,
    );
    semantic(&r, "chevron-One");
}

/// A section's body rows are rows however the section is drawn; its header and
/// footer are not.
#[test]
fn a_sections_rows_hold_marks_and_its_header_and_footer_do_not() {
    let r = boot(
        r#"component App
  view
    column testId="root"
      list appearance="none"
        section appearance="none"
          header
            row
              text "Header"
              image "symbol:forward-chevron" testId="header"
          link href="/b"
            text "B"
            image "symbol:forward-chevron" testId="body"
          footer
            row
              text "Footer"
              image "symbol:forward-chevron" testId="footer"
"#,
    );
    semantic(&r, "body");
    artwork(&r, "header");
    artwork(&r, "footer");
}

/// A swipe row's disclosure is in its content: a `delete=` row's, and the
/// content a hand-written swipe row names, not its action side.
#[test]
fn a_swipe_rows_content_holds_its_mark_and_its_actions_do_not() {
    let r = boot(
        r#"component App
  state n = 0
  action remove
    n = n + 1
  view
    column testId="root"
      list
        link href="/b" delete=remove
          text "B"
          image "symbol:forward-chevron" testId="deleted"
        scroll swipeContent="content-c" height=44 testId="swiped"
          link href="/c" id="content-c"
            text "C"
            image "symbol:forward-chevron" testId="content"
          button press=remove
            text "More"
            image "symbol:forward-chevron" testId="action"
"#,
    );
    semantic(&r, "deleted");
    semantic(&r, "content");
    artwork(&r, "action");
}

/// The walk goes through a control that carries the row's texts and stops at
/// one that does not (a labelled More beside the row's title, an expander whose
/// face is a branch's chevron), at an image with a press of its own and at a
/// popover; a nested list's rows, and a list that is itself a row, are their
/// own; a chevron spelled by a template is artwork.
#[test]
fn only_a_control_carrying_the_rows_texts_owns_its_chevron() {
    let r = boot(
        r#"component App
  state name = "forward-chevron"
  state open = true
  state n = 0
  action next
    n = n + 1
  view
    column testId="root"
      list
        row
          link href="/c" flex=1
            text "Carried"
            image "symbol:forward-chevron" testId="carried"
          button press=next aria-label="Star"
            image "symbol:star"
        row
          text "Title"
          button press=next
            text "More"
            image "symbol:forward-chevron" testId="more"
        row
          text "Expander"
          button press=next aria-label="Expand"
            if open
              image "symbol:forward-chevron" testId="expander"
        row
          text "Pressed"
          image "symbol:forward-chevron" press=next testId="pressed"
        row
          text "Popover"
          column popover="auto" id="pop"
            row
              text "In the popover"
              image "symbol:forward-chevron" testId="in-popover"
        row
          text "Computed"
          image `symbol:${name}` testId="computed"
        list
          row
            text "Inner"
            image "symbol:forward-chevron" testId="inner"
"#,
    );
    semantic(&r, "carried");
    semantic(&r, "inner");
    for site in ["more", "expander", "pressed", "in-popover", "computed"] {
        artwork(&r, site);
    }
}

/// `disclosure="always"` on a mark says `always`; elsewhere it is refused
/// alone, at the attribute, and any other value at the value, among the
/// view's other refusals.
#[test]
fn disclosure_always_is_a_marks_mode_and_is_refused_elsewhere() {
    let r = boot(
        r#"component App
  view
    column testId="root"
      list
        row
          text "Always"
          image "symbol:forward-chevron" disclosure="always" testId="always"
"#,
    );
    assert_eq!(mark(&r, "always").0.as_deref(), Some("always"));
    let refused = |source: &str| -> Vec<(String, u32, u32, String)> {
        contract::compile_path_source_all(std::path::Path::new("app.contract"), source, false)
            .err()
            .expect("refused")
            .into_iter()
            .map(|e| (e.id, e.span.line, e.span.col, e.message))
            .collect()
    };
    let misplaced = refused("component App\n  view\n    column\n      list\n        link href=\"/a\" disclosure=\"none\"\n          text \"A\"\n");
    assert_eq!(
        misplaced.iter().map(|e| e.0.as_str()).collect::<Vec<_>>(),
        ["lower-disclosure-placement"],
        "{misplaced:#?}"
    );
    assert_eq!(
        (misplaced[0].1, misplaced[0].2),
        (5, 24),
        "at the attribute"
    );
    assert!(
        misplaced[0].3.contains("Remove the attribute"),
        "{}",
        misplaced[0].3
    );
    let none = refused("component App\n  view\n    column\n      list\n        row\n          image \"symbol:forward-chevron\" disclosure=\"none\"\n");
    assert_eq!(none[0].0, "lower-disclosure-value", "{none:#?}");
    assert_eq!((none[0].1, none[0].2), (6, 53), "at the value");
    assert!(none[0].3.contains("Omit the attribute"), "{}", none[0].3);
    let other = refused("component App\n  view\n    column\n      list\n        row\n          image \"symbol:forward-chevron\" disclosure=true\n      text \"x\" bogus=1\n");
    assert!(
        other
            .iter()
            .any(|e| e.0 == "lower-disclosure-value" && e.3.contains("literal string")),
        "{other:#?}"
    );
    assert!(
        other.len() > 1,
        "the view's other refusal is reported too: {other:#?}"
    );
}

/// A cell row that is a chevron image with `delete=` compiles: its swipe scroll
/// keeps the image's identity and takes no mark, its image does.
#[test]
fn a_chevron_image_row_with_a_delete_keeps_its_mark_on_the_image() {
    let r = boot(
        r#"component App
  state n = 0
  action remove
    n = n + 1
  view
    column testId="root"
      list
        image "symbol:forward-chevron" delete=remove testId="image-row"
"#,
    );
    semantic(&r, "image-row");
}

/// A hand-written swipe row's content is found by the name lowering matches,
/// a template of literals included, and its trailing action is artwork.
#[test]
fn a_hand_written_swipe_rows_named_content_holds_its_mark() {
    let r = boot(
        r#"component App
  state n = 0
  action remove
    n = n + 1
  view
    column testId="root"
      list
        scroll swipeContent="body-a" swipeTrailing="act-a" height=44 width=300 overflow-x="scroll" overflow-y="hidden"
          row
            link href="/a" id=`body-a` width=300
              text "A"
              image "symbol:forward-chevron" disclosure="always" testId="content"
            button id="act-a" press=remove width=80
              text "Delete"
              image "symbol:forward-chevron" testId="action"
"#,
    );
    assert_eq!(mark(&r, "content").0.as_deref(), Some("always"));
    artwork(&r, "action");
}

/// The row's texts are those outside its presentations and nested lists: a
/// title link beside a popover with its own label still holds them all; a list
/// in a row walks its own rows; a row whose root's face is the chevron alone is
/// still a row.
#[test]
fn a_rows_texts_stop_at_its_popovers_and_nested_lists() {
    let r = boot(
        r#"component App
  state n = 0
  action open
    n = n + 1
  view
    column testId="root"
      list
        row
          link href="/t" flex=1
            text "Title"
            image "symbol:forward-chevron" testId="titled"
          column popover="auto" id="pop"
            text "In the popover"
            image "symbol:forward-chevron" testId="in-popover"
        row
          text "Holds a list"
          list
            row
              text "Nested"
              image "symbol:forward-chevron" testId="nested"
        button press=open aria-label="Open" testId="glyph-row"
          image "symbol:forward-chevron" testId="glyph-root"
"#,
    );
    semantic(&r, "titled");
    semantic(&r, "nested");
    semantic(&r, "glyph-root");
    artwork(&r, "in-popover");
}

/// Each site keeps its own mode across branch arms and repeated instances.
#[test]
fn each_site_keeps_its_mode_across_branches_and_repeats() {
    let r = boot(
        r#"component App
  view
    column testId="root"
      list
        for x in ["a", "b"] key=x
          row
            text x
            if x == "a"
              image "symbol:forward-chevron" disclosure="always" testId=`each-${x}`
            else
              image "symbol:forward-chevron" testId=`each-${x}`
"#,
    );
    assert_eq!(mark(&r, "each-a").0.as_deref(), Some("always"));
    assert_eq!(mark(&r, "each-b").0.as_deref(), Some("semantic"));
}

/// A slot's one fill placed both in a row and outside every row has one
/// identity and is artwork: its `disclosure` is refused once, at the attribute,
/// whatever its value; one placed twice outside lists is refused once too.
#[test]
fn a_slot_fill_placed_twice_is_refused_once() {
    let refused = |source: &str| -> Vec<(String, u32, u32)> {
        contract::compile_path_source_all(std::path::Path::new("app.contract"), source, false)
            .err()
            .expect("refused")
            .into_iter()
            .map(|e| (e.id, e.span.line, e.span.col))
            .collect()
    };
    let inside_and_out = refused(
        "component App\n  view\n    column\n      Twice()\n        image \"symbol:forward-chevron\" disclosure=\"none\"\n\ncomponent Twice\n  slot\n  view\n    column\n      list\n        row\n          children\n      children\n",
    );
    assert_eq!(
        inside_and_out,
        [("lower-disclosure-placement".to_owned(), 5, 40)],
        "{inside_and_out:#?}"
    );
    let outside_twice = refused(
        "component App\n  view\n    column\n      Twice()\n        image \"symbol:forward-chevron\" disclosure=\"always\"\n\ncomponent Twice\n  slot\n  view\n    column\n      children\n      children\n",
    );
    assert_eq!(
        outside_twice,
        [("lower-disclosure-placement".to_owned(), 5, 40)],
        "{outside_twice:#?}"
    );
}
