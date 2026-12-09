use quick_xml::events::Event;
use quick_xml::reader::NsReader;
use quick_xml::writer::Writer;
use std::env;
use std::fs;
use std::io::Cursor;
use std::time::{Duration, Instant};

fn ms(d: Duration) -> String {
    let us = d.as_micros();
    format!("{}.{:03}", us / 1000, us % 1000)
}

fn stream_quickxml(src: &[u8]) -> usize {
    let mut reader = NsReader::from_reader(src);
    let mut buf = Vec::new();
    let mut count = 0usize;
    loop {
        match reader.read_event_into(&mut buf).unwrap() {
            Event::Eof => break,
            Event::Start(e) | Event::Empty(e) => {
                count += 1 + e.attributes().count();
            }
            _ => {}
        }
        buf.clear();
    }
    count
}

fn query_roxmltree(doc: &roxmltree::Document) -> usize {
    let mut elems = 0usize;
    let mut attrs = 0usize;
    let mut text_bytes = 0usize;
    for node in doc.root().descendants() {
        if node.is_element() {
            elems += 1;
            attrs += node.attributes().len();
        } else if node.is_text() {
            text_bytes += node.text().unwrap_or("").len();
        }
    }
    elems * 1000 + attrs + (text_bytes & 1023)
}

fn write_quickxml(doc: &roxmltree::Document) -> usize {
    let mut w = Writer::new(Cursor::new(Vec::with_capacity(doc.input_text().len())));
    fn rec(w: &mut Writer<Cursor<Vec<u8>>>, n: roxmltree::Node) {
        if n.is_root() {
            for c in n.children() {
                rec(w, c);
            }
        } else if n.is_element() {
            let tag = n.tag_name().name();
            let mut elem = quick_xml::events::BytesStart::new(tag);
            for a in n.attributes() {
                elem.push_attribute((a.name(), a.value()));
            }
            if n.first_child().is_none() {
                w.write_event(Event::Empty(elem)).unwrap();
            } else {
                w.write_event(Event::Start(elem)).unwrap();
                for c in n.children() {
                    rec(w, c);
                }
                w.write_event(Event::End(quick_xml::events::BytesEnd::new(tag)))
                    .unwrap();
            }
        } else if n.is_text() {
            let t = n.text().unwrap_or("");
            if !t.trim().is_empty() {
                w.write_event(Event::Text(quick_xml::events::BytesText::new(t)))
                    .unwrap();
            }
        }
    }
    rec(&mut w, doc.root());
    w.into_inner().into_inner().len()
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let text = fs::read_to_string(&args[1]).unwrap();
    let reps: usize = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(5);
    let mode = args.get(3).map(|s| s.as_str()).unwrap_or("all");

    if mode == "all" || mode == "stream" {
        let mut check = 0usize;
        let mut best = Duration::MAX;
        for _ in 0..reps {
            let t0 = Instant::now();
            check = stream_quickxml(text.as_bytes());
            best = best.min(t0.elapsed());
        }
        println!("stream {} {}", check, ms(best));
        if mode == "stream" {
            return;
        }
    }

    let opt = roxmltree::ParsingOptions { allow_dtd: true, ..Default::default() };
    let mut best_dom = Duration::MAX;
    for _ in 0..reps {
        let t0 = Instant::now();
        let doc = roxmltree::Document::parse_with_options(&text, opt).unwrap();
        std::hint::black_box(&doc);
        best_dom = best_dom.min(t0.elapsed());
    }
    let doc = roxmltree::Document::parse_with_options(&text, opt).unwrap();
    println!("dom {} {}", doc.descendants().count(), ms(best_dom));
    if mode == "dom" {
        return;
    }

    let mut check = 0usize;
    let mut best_q = Duration::MAX;
    for _ in 0..reps {
        let t0 = Instant::now();
        check = query_roxmltree(&doc);
        best_q = best_q.min(t0.elapsed());
    }
    println!("query {} {}", check, ms(best_q));

    let mut best_w = Duration::MAX;
    for _ in 0..reps {
        let t0 = Instant::now();
        check = write_quickxml(&doc);
        best_w = best_w.min(t0.elapsed());
    }
    println!("write {} {}", check, ms(best_w));
}
