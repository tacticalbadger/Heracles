//! Mind maps from other programs' files: OPML and FreeMind read, and OPML
//! written.

use heracles_core::doc::mindmap::{CUT_NOTICE, MAX_TOPICS, MindMap, Relation, Side, Topic};
use heracles_core::doc::{Document, Node};
use heracles_core::formats::ReadError;
use heracles_core::formats::freemind::freemind_to_map;
use heracles_core::formats::opml::{map_to_opml, opml_to_map};

fn opml(head_title: &str, body: &str) -> Vec<u8> {
    format!(r#"<?xml version="1.0" encoding="UTF-8"?><opml version="2.0"><head><title>{head_title}</title></head><body>{body}</body></opml>"#)
        .into_bytes()
}

fn freemind(nodes: &str) -> Vec<u8> {
    format!(r#"<map version="1.0.1">{nodes}</map>"#).into_bytes()
}

fn titles(topics: &[Topic]) -> Vec<String> {
    topics.iter().map(Topic::plain_title).collect()
}

fn note_text(topic: &Topic) -> String {
    Document { root: Node::new("doc").with_content(topic.note.clone()) }.plain_text()
}

/// How many topics deep the deepest lies, the centre being 0.
fn depth(map: &MindMap) -> usize {
    let mut deepest = 0;
    let mut stack = vec![(&map.centre, 0)];
    while let Some((topic, at)) = stack.pop() {
        deepest = deepest.max(at);
        stack.extend(topic.children.iter().map(|child| (child, at + 1)));
    }
    deepest
}

fn is_damaged<T: std::fmt::Debug>(result: Result<T, ReadError>) -> bool {
    matches!(result, Err(ReadError::Damaged(_)))
}

// OPML read.

#[test]
fn opml_comes_in_with_its_topics_notes_links_and_ticks() {
    let body = r#"<outline text="Garden">
        <outline text="Beds" _note="Dig in March&#10;Add compost" url="https://example.com/beds" _status="checked">
            <outline title="Leeks" htmlUrl="mailto:plot@example.com" _status="unchecked"/>
        </outline>
        <outline text="Shed" url="javascript:alert(1)"/>
        <outline text="Pond" url="file:///etc/hosts"/>
    </outline>"#;
    let map = opml_to_map(&opml("", body)).unwrap();
    assert_eq!(map.centre.plain_title(), "Garden");
    assert_eq!(titles(&map.centre.children), ["Beds", "Shed", "Pond"]);
    let beds = &map.centre.children[0];
    assert_eq!(beds.note.len(), 2, "a paragraph to a line");
    assert_eq!(note_text(beds), "Dig in March\nAdd compost");
    assert_eq!(beds.href.as_deref(), Some("https://example.com/beds"));
    assert_eq!(beds.check, Some(true));
    let leeks = &beds.children[0];
    assert_eq!(leeks.plain_title(), "Leeks");
    assert_eq!(leeks.href.as_deref(), Some("mailto:plot@example.com"));
    assert_eq!(leeks.check, Some(false));
    assert_eq!(map.centre.children[1].href, None, "only the web and mail are links");
    assert_eq!(map.centre.children[2].href, None);
    assert!(map.floating.is_empty());
}

#[test]
fn an_opml_top_outline_named_as_the_file_is_the_centre_and_the_others_float() {
    let body = r#"<outline text="Plans"><outline text="Spring"/></outline><outline text="Loose"/><outline text="Ends"/>"#;
    let map = opml_to_map(&opml("Plans", body)).unwrap();
    assert_eq!(map.centre.plain_title(), "Plans");
    assert_eq!(titles(&map.centre.children), ["Spring"]);
    assert_eq!(titles(&map.floating), ["Loose", "Ends"]);
}

#[test]
fn a_lone_opml_top_outline_is_the_centre() {
    let map = opml_to_map(&opml("Something else", r#"<outline text="Only"><outline text="Child"/></outline>"#)).unwrap();
    assert_eq!(map.centre.plain_title(), "Only");
    assert_eq!(titles(&map.centre.children), ["Child"]);
}

#[test]
fn opml_with_several_top_outlines_is_centred_on_its_title() {
    let map = opml_to_map(&opml("Week", r#"<outline text="Monday"/><outline text="Tuesday"/>"#)).unwrap();
    assert_eq!(map.centre.plain_title(), "Week");
    assert_eq!(titles(&map.centre.children), ["Monday", "Tuesday"]);
    assert!(map.floating.is_empty());
}

// OPML written.

#[test]
fn opml_goes_out_and_comes_back() {
    let mut beds = Topic::titled("Beds");
    beds.note = vec![
        Node::new("paragraph").with_content(vec![Node::text("Dig in March", Vec::new())]),
        Node::new("paragraph").with_content(vec![Node::text("Add compost", Vec::new())]),
    ];
    beds.href = Some("https://example.com/beds".into());
    beds.children.push(Topic::titled("Leeks"));
    let mut centre = Topic::titled("Garden");
    centre.children = vec![beds, Topic::titled("Shed")];
    let map = MindMap { centre, floating: vec![Topic::titled("Loose"), Topic::titled("Ends")], ..MindMap::default() };

    let written = map_to_opml(&map);
    assert!(written.contains(r#"<opml version="2.0">"#), "{written}");
    assert!(written.contains("<title>Garden</title>"), "{written}");
    let back = opml_to_map(written.as_bytes()).unwrap();
    assert_eq!(back.centre.plain_title(), "Garden");
    assert_eq!(titles(&back.centre.children), ["Beds", "Shed"]);
    let beds = &back.centre.children[0];
    assert_eq!(note_text(beds), "Dig in March\nAdd compost");
    assert_eq!(beds.href.as_deref(), Some("https://example.com/beds"));
    assert_eq!(titles(&beds.children), ["Leeks"]);
    assert_eq!(titles(&back.floating), ["Loose", "Ends"]);
}

#[test]
fn opml_escapes_what_xml_would_read() {
    let title = "<a & \"b\">";
    let mut centre = Topic::titled(title);
    centre.children.push(Topic::titled("bell\u{7}tab\tend"));
    let written = map_to_opml(&MindMap { centre, ..MindMap::default() });
    assert!(!written.contains('\u{7}'), "control characters are left out");
    let back = opml_to_map(written.as_bytes()).unwrap();
    assert_eq!(back.centre.plain_title(), title);
    assert_eq!(back.centre.children[0].plain_title(), "belltab\tend");
}

// FreeMind read.

#[test]
fn freemind_comes_in() {
    let nodes = r##"<node TEXT="Holiday" ID="ID_1" FOLDED="true">
        <cloud COLOR="#f0f0f0"/>
        <hook NAME="MapStyle"><map_styles><stylenode TEXT="Default"><node TEXT="not a topic"/></stylenode></map_styles></hook>
        <node TEXT="Packing" ID="ID_2" POSITION="left" LINK="https://example.com/list" FOLDED="true">
            <icon BUILTIN="button_ok"/><icon BUILTIN="full-3"/><icon BUILTIN="flag-blue"/><icon BUILTIN="no-such-icon"/>
            <richcontent TYPE="NOTE"><html><body><p>Socks</p><ul><li>Hat</li></ul></body></html></richcontent>
            <node TEXT="Boots" ID="ID_3"><cloud/><arrowlink DESTINATION="ID_4"/></node>
            <node TEXT="Map" ID="ID_5" LINK="#ID_3"/>
            <hook NAME="FirstGroupNode"><node TEXT="not a topic"/></hook>
            <edge COLOR="#000000"/><font SIZE="12"/><attribute NAME="a" VALUE="b"/>
        </node>
        <node ID="ID_4" POSITION="right">
            <richcontent TYPE="NODE"><html><body><p>Train <b>times</b></p></body></html></richcontent>
            <richcontent TYPE="NOTE"><html><body>Just words</body></html></richcontent>
        </node>
    </node>"##;
    let map = freemind_to_map(&freemind(nodes)).unwrap();
    let centre = &map.centre;
    assert_eq!(centre.plain_title(), "Holiday");
    assert_eq!(centre.id, "ID_1");
    assert!(centre.folded);
    assert!(centre.boundaries.is_empty(), "a cloud on the centre is left out");
    assert_eq!(titles(&centre.children), ["Packing", "Train times"], "only a node's own nodes are topics");

    let packing = &centre.children[0];
    assert_eq!(packing.id, "ID_2");
    assert_eq!(packing.side, Some(Side::Left));
    assert_eq!(packing.href.as_deref(), Some("https://example.com/list"));
    assert!(packing.folded);
    assert_eq!(packing.markers, ["✅", "3️⃣", "🚩"]);
    assert_eq!(note_text(packing), "Socks\nHat");
    assert_eq!(titles(&packing.children), ["Boots", "Map"]);
    assert_eq!(packing.boundaries.len(), 1);
    assert_eq!((packing.boundaries[0].first, packing.boundaries[0].last), (0, 0), "a cloud is round its node");
    assert_eq!(packing.children[1].href, None, "a link to another node is left out");
    assert_eq!(packing.children[0].side, None, "a side is read on a main topic alone");

    let train = &centre.children[1];
    assert_eq!(train.side, Some(Side::Right));
    assert_eq!(note_text(train), "Just words");
    assert_eq!(map.relations, [Relation { from: "ID_3".into(), to: "ID_4".into(), title: String::new() }]);
    assert!(map.floating.is_empty());
}

#[test]
fn a_freeplane_nodes_details_are_its_note_before_its_note() {
    let nodes = r#"<node TEXT="Root"><node TEXT="Ferry">
        <richcontent TYPE="NOTE"><html><body><p>Book ahead</p></body></html></richcontent>
        <richcontent TYPE="DETAILS"><html><body><p>Leaves at nine</p></body></html></richcontent>
        <richcontent TYPE="DETAILS" CONTENT-TYPE="plain/auto"/>
    </node></node>"#;
    let map = freemind_to_map(&freemind(nodes)).unwrap();
    assert_eq!(note_text(&map.centre.children[0]), "Leaves at nine\nBook ahead");
}

#[test]
fn a_freemind_arrow_to_a_node_that_is_not_there_is_left_out() {
    let nodes = r#"<node TEXT="Root" ID="ID_1"><node TEXT="A" ID="ID_2"><arrowlink DESTINATION="ID_404"/><arrowlink DESTINATION="ID_2"/><arrowlink DESTINATION="ID_1"/></node></node>"#;
    let map = freemind_to_map(&freemind(nodes)).unwrap();
    assert_eq!(map.relations, [Relation { from: "ID_2".into(), to: "ID_1".into(), title: String::new() }]);
}

#[test]
fn a_freeplane_note_with_nbsp_is_read() {
    let nodes = r#"<node TEXT="Root&nbsp;one &copy; &mdash; &amp; &#233;"><richcontent TYPE="NOTE"><html><body><p>a&nbsp;b &hellip;</p></body></html></richcontent></node>"#;
    let map = freemind_to_map(&freemind(nodes)).unwrap();
    assert_eq!(map.centre.plain_title(), "Root\u{a0}one © — & é");
    assert_eq!(note_text(&map.centre), "a\u{a0}b …");
}

#[test]
fn a_name_xml_has_not_and_html_has_not_is_read_as_it_was_written() {
    let map = freemind_to_map(&freemind(r#"<node TEXT="Fish &chips; &lt;3"/>"#)).unwrap();
    assert_eq!(map.centre.plain_title(), "Fish &chips; <3");
}

// Files that are not what they say, and files made to hurt.

#[test]
fn a_file_that_is_not_xml_is_refused() {
    assert!(is_damaged(opml_to_map(b"just some words")));
    assert!(is_damaged(freemind_to_map(b"just some words")));
    assert_eq!(opml_to_map(b"<html/>").unwrap_err(), ReadError::NotThisKind("an OPML file"));
    assert_eq!(freemind_to_map(b"<html/>").unwrap_err(), ReadError::NotThisKind("a FreeMind map"));
}

#[test]
fn a_document_type_is_refused() {
    let doctype = r#"<?xml version="1.0"?><!DOCTYPE x [<!ENTITY big "boom">]>"#;
    assert!(is_damaged(opml_to_map(format!(r#"{doctype}<opml version="2.0"><body><outline text="&big;"/></body></opml>"#).as_bytes())));
    assert!(is_damaged(freemind_to_map(format!(r#"{doctype}<map><node TEXT="&big;"/></map>"#).as_bytes())));
}

#[test]
fn an_opml_file_nested_five_thousand_deep_is_read() {
    let depth_of_file = 5_000;
    let body = format!("{}{}", r#"<outline text="deep">"#.repeat(depth_of_file), "</outline>".repeat(depth_of_file));
    let map = opml_to_map(&opml("", &body)).unwrap();
    assert_eq!(map.topic_count(), depth_of_file, "every topic is kept");
    assert_eq!(depth(&map), 100, "what is deeper hangs from the limit");
}

#[test]
fn a_freemind_file_nested_five_thousand_deep_is_read() {
    let depth_of_file = 5_000;
    let nodes = format!("{}{}", r#"<node TEXT="deep">"#.repeat(depth_of_file), "</node>".repeat(depth_of_file));
    let map = freemind_to_map(&freemind(&nodes)).unwrap();
    assert_eq!(map.topic_count(), depth_of_file, "every topic is kept");
    assert_eq!(depth(&map), 100, "what is deeper hangs from the limit");
}

#[test]
fn a_file_of_twenty_five_thousand_topics_is_cut_and_says_so() {
    let children = r#"<outline text="leaf"/>"#.repeat(25_000);
    let map = opml_to_map(&opml("", &format!(r#"<outline text="Root">{children}</outline>"#))).unwrap();
    assert_eq!(map.topic_count(), MAX_TOPICS + 1);
    assert_eq!(map.floating.last().unwrap().plain_title(), CUT_NOTICE);

    let children = r#"<node TEXT="leaf"/>"#.repeat(25_000);
    let map = freemind_to_map(&freemind(&format!(r#"<node TEXT="Root">{children}</node>"#))).unwrap();
    assert_eq!(map.topic_count(), MAX_TOPICS + 1);
    assert_eq!(titles(&map.floating), [CUT_NOTICE]);
}

#[test]
fn a_file_of_exactly_twenty_thousand_topics_is_not_cut() {
    let children = r#"<outline text="leaf"/>"#.repeat(MAX_TOPICS - 1);
    let map = opml_to_map(&opml("", &format!(r#"<outline text="Root">{children}</outline>"#))).unwrap();
    assert_eq!(map.topic_count(), MAX_TOPICS);
    assert!(map.floating.is_empty());
}
