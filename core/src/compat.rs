//! Python-compatible output: JSON layout, number formatting and rounding exactly as the old
//! Python backend wrote them. Files such as colors.json are compared byte for byte by the golden
//! tests and read by people, so they stay the same. New code should not lean on `truthy`.

use serde_json::Value;

/// `round()` as Python does it: halves go to the even neighbour.
pub fn round(x: f64) -> f64 {
    x.round_ties_even()
}

/// Python's truthiness, for `a or b` on JSON values.
pub fn truthy(v: &Value) -> bool {
    match v {
        Value::Null => false,
        Value::Bool(b) => *b,
        Value::Number(n) => n.as_f64().is_some_and(|f| f != 0.0),
        Value::String(s) => !s.is_empty(),
        Value::Array(a) => !a.is_empty(),
        Value::Object(o) => !o.is_empty(),
    }
}

/// `repr(float)`: the shortest text that reads back the same, exponents as `1e-05`.
pub fn float(f: f64) -> String {
    let text = format!("{f:?}");
    match text.split_once('e') {
        Some((mantissa, exp)) => {
            let (sign, digits) = match exp.strip_prefix('-') {
                Some(d) => ('-', d),
                None => ('+', exp),
            };
            let mantissa = mantissa.strip_suffix(".0").unwrap_or(mantissa);
            format!("{mantissa}e{sign}{digits:0>2}")
        }
        None => text,
    }
}

fn number(n: &serde_json::Number) -> String {
    if n.is_f64() {
        float(n.as_f64().unwrap_or(0.0))
    } else {
        n.to_string()
    }
}

/// `str(value)` for a JSON value, except that true, false and null are written as in JSON.
pub fn str(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Number(n) => number(n),
        Value::Bool(true) => "true".into(),
        Value::Bool(false) => "false".into(),
        Value::Null => "null".into(),
        other => dumps(other, None),
    }
}

/// `f"{x:g}"`: six significant digits, trailing zeros dropped.
pub fn g(x: f64) -> String {
    if x == 0.0 {
        return "0".into();
    }
    let sci = format!("{x:.5e}");
    let (mantissa, exp) = sci.split_once('e').unwrap_or((&sci, "0"));
    let exp: i32 = exp.parse().unwrap_or(0);
    let trim = |s: &str| -> String {
        if s.contains('.') {
            s.trim_end_matches('0').trim_end_matches('.').to_string()
        } else {
            s.to_string()
        }
    };
    if !(-4..6).contains(&exp) {
        let sign = if exp < 0 { '-' } else { '+' };
        format!("{}e{sign}{:02}", trim(mantissa), exp.abs())
    } else {
        trim(&format!("{x:.*}", (5 - exp) as usize))
    }
}

fn string(s: &str, ascii: bool, out: &mut String) {
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            '\u{08}' => out.push_str("\\b"),
            '\u{0c}' => out.push_str("\\f"),
            c if (c as u32) < 0x20 || ascii && (c as u32) > 0x7e && (c as u32) != 0x7f => {
                let mut units = [0u16; 2];
                for unit in c.encode_utf16(&mut units) {
                    out.push_str(&format!("\\u{unit:04x}"));
                }
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

fn write(v: &Value, indent: Option<usize>, ascii: bool, depth: usize, out: &mut String) {
    let newline = |out: &mut String, depth: usize| {
        if let Some(width) = indent {
            out.push('\n');
            out.push_str(&" ".repeat(width * depth));
        }
    };
    let comma = if indent.is_some() { "," } else { ", " };
    match v {
        Value::Null => out.push_str("null"),
        Value::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Value::Number(n) => out.push_str(&number(n)),
        Value::String(s) => string(s, ascii, out),
        Value::Array(items) if items.is_empty() => out.push_str("[]"),
        Value::Object(map) if map.is_empty() => out.push_str("{}"),
        Value::Array(items) => {
            out.push('[');
            for (i, item) in items.iter().enumerate() {
                if i > 0 {
                    out.push_str(comma);
                }
                newline(out, depth + 1);
                write(item, indent, ascii, depth + 1, out);
            }
            newline(out, depth);
            out.push(']');
        }
        Value::Object(map) => {
            out.push('{');
            for (i, (key, item)) in map.iter().enumerate() {
                if i > 0 {
                    out.push_str(comma);
                }
                newline(out, depth + 1);
                string(key, ascii, out);
                out.push_str(": ");
                write(item, indent, ascii, depth + 1, out);
            }
            newline(out, depth);
            out.push('}');
        }
    }
}

/// `json.dumps(value)` or `json.dumps(value, indent=n)`: same spacing, non-ASCII escaped.
pub fn dumps(v: &Value, indent: Option<usize>) -> String {
    let mut out = String::new();
    write(v, indent, true, 0, &mut out);
    out
}

/// `json.dumps(value, indent=n, ensure_ascii=False)`: letters like é stay as they are.
pub fn dumps_unicode(v: &Value, indent: Option<usize>) -> String {
    let mut out = String::new();
    write(v, indent, false, 0, &mut out);
    out
}

/// `repr(value)`, as Python shows a value inside a message: 'text', True, [1, 2], {'a': None}.
pub fn repr(v: &Value) -> String {
    match v {
        Value::String(s) => {
            let quote = if s.contains('\'') && !s.contains('"') { '"' } else { '\'' };
            let mut out = String::from(quote);
            for c in s.chars() {
                match c {
                    '\\' => out.push_str("\\\\"),
                    '\n' => out.push_str("\\n"),
                    '\r' => out.push_str("\\r"),
                    '\t' => out.push_str("\\t"),
                    c if c == quote => {
                        out.push('\\');
                        out.push(c);
                    }
                    c if (c as u32) < 0x20 || c as u32 == 0x7f => out.push_str(&format!("\\x{:02x}", c as u32)),
                    c => out.push(c),
                }
            }
            out.push(quote);
            out
        }
        Value::Array(items) => format!("[{}]", items.iter().map(repr).collect::<Vec<_>>().join(", ")),
        Value::Object(map) => {
            let fields: Vec<String> = map.iter().map(|(k, v)| format!("{}: {}", repr(&Value::from(k.as_str())), repr(v))).collect();
            format!("{{{}}}", fields.join(", "))
        }
        other => str(other),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn json_layout_matches_python() {
        let v = json!({"a": 1, "b": [1.0, "é\n"], "c": {}, "d": []});
        assert_eq!(dumps(&v, None), r#"{"a": 1, "b": [1.0, "\u00e9\n"], "c": {}, "d": []}"#);
        assert_eq!(dumps(&v, Some(2)), "{\n  \"a\": 1,\n  \"b\": [\n    1.0,\n    \"\\u00e9\\n\"\n  ],\n  \"c\": {},\n  \"d\": []\n}");
        assert_eq!(dumps(&json!("😀"), None), r#""\ud83d\ude00""#);
    }

    #[test]
    fn numbers_match_python() {
        assert_eq!(float(0.82), "0.82");
        assert_eq!(float(1.0), "1.0");
        assert_eq!(float(0.00001), "1e-05");
        assert_eq!(float(1e16), "1e+16");
        assert_eq!(float(1.5e-7), "1.5e-07");
        assert_eq!(g(0.6), "0.6");
        assert_eq!(g(1.0), "1");
        assert_eq!(g(0.123456789), "0.123457");
        assert_eq!(g(0.00001234), "1.234e-05");
        assert_eq!(g(1234567.0), "1.23457e+06");
        assert_eq!(round(0.5), 0.0);
        assert_eq!(round(1.5), 2.0);
        assert_eq!(round(2.5), 2.0);
    }

    #[test]
    fn values_are_shown_python_style_but_json_literals() {
        assert_eq!(repr(&json!({"a": [1, 2.0, true, null], "b": "it's", "c": "x\ny", "d": "say \"hi\" it's"})),
                   r#"{'a': [1, 2.0, true, null], 'b': "it's", 'c': 'x\ny', 'd': 'say "hi" it\'s'}"#);
        assert_eq!(dumps_unicode(&json!({"a": "é\n\u{1}"}), None), "{\"a\": \"é\\n\\u0001\"}");
        assert_eq!(dumps(&json!({"a": "é"}), None), "{\"a\": \"\\u00e9\"}");
    }
}
