//! Quotatura degli argomenti compatibile con `CommandLineToArgvW` (e con il parser di
//! powershell.exe): serve per `lpParameters` di `ShellExecuteExW`, che vuole una sola stringa.

/// Quota un argomento in modo che `CommandLineToArgvW` lo restituisca identico.
pub fn quota_argomento(a: &str) -> String {
    if !a.is_empty() && !a.contains([' ', '\t', '\n', '\x0b', '"']) {
        return a.to_string();
    }
    let mut out = String::with_capacity(a.len() + 2);
    out.push('"');
    let mut barre = 0;
    for ch in a.chars() {
        match ch {
            '\\' => barre += 1,
            '"' => {
                // Le barre prima di una virgoletta si raddoppiano, e la virgoletta si scappa.
                out.extend(std::iter::repeat_n('\\', barre * 2 + 1));
                out.push('"');
                barre = 0;
            }
            _ => {
                out.extend(std::iter::repeat_n('\\', barre));
                out.push(ch);
                barre = 0;
            }
        }
    }
    // Le barre finali stanno prima della virgoletta di chiusura: si raddoppiano.
    out.extend(std::iter::repeat_n('\\', barre * 2));
    out.push('"');
    out
}

/// Unisce gli argomenti quotati con uno spazio.
pub fn riga_di_comando(args: &[String]) -> String {
    args.iter()
        .map(|a| quota_argomento(a))
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod test {
    use super::*;

    /// Port in Rust delle regole di `CommandLineToArgvW` per gli argomenti dopo il primo:
    /// 2n barre + `"` -> n barre e cambio di stato; 2n+1 barre + `"` -> n barre e `"`;
    /// barre non seguite da `"` -> letterali; spazi e tab fuori dalle virgolette separano.
    fn analizza(riga: &str) -> Vec<String> {
        let c: Vec<char> = riga.chars().collect();
        let mut out = Vec::new();
        let mut i = 0;
        loop {
            while i < c.len() && (c[i] == ' ' || c[i] == '\t') {
                i += 1;
            }
            if i >= c.len() {
                return out;
            }
            let mut arg = String::new();
            let mut tra_virgolette = false;
            while i < c.len() {
                let ch = c[i];
                if !tra_virgolette && (ch == ' ' || ch == '\t') {
                    break;
                }
                if ch == '\\' {
                    let mut n = 0;
                    while i < c.len() && c[i] == '\\' {
                        n += 1;
                        i += 1;
                    }
                    if i < c.len() && c[i] == '"' {
                        arg.extend(std::iter::repeat_n('\\', n / 2));
                        if n % 2 == 1 {
                            arg.push('"');
                            i += 1;
                        }
                    } else {
                        arg.extend(std::iter::repeat_n('\\', n));
                    }
                    continue;
                }
                if ch == '"' {
                    if tra_virgolette && i + 1 < c.len() && c[i + 1] == '"' {
                        arg.push('"');
                        i += 2;
                        continue;
                    }
                    tra_virgolette = !tra_virgolette;
                    i += 1;
                    continue;
                }
                arg.push(ch);
                i += 1;
            }
            out.push(arg);
        }
    }

    #[test]
    fn vuoto_diventa_due_virgolette() {
        assert_eq!(quota_argomento(""), "\"\"");
    }

    #[test]
    fn semplice_resta_com_e() {
        assert_eq!(quota_argomento("abc"), "abc");
        assert_eq!(quota_argomento(r"C:\dati\x.json"), r"C:\dati\x.json");
        assert_eq!(quota_argomento(r"fine\"), r"fine\");
    }

    #[test]
    fn spazio() {
        assert_eq!(quota_argomento("a b"), "\"a b\"");
    }

    #[test]
    fn virgoletta() {
        assert_eq!(quota_argomento("a\"b"), r#""a\"b""#);
    }

    #[test]
    fn barra_prima_della_virgoletta() {
        // a\"b  ->  "a\\\"b"
        assert_eq!(quota_argomento("a\\\"b"), r#""a\\\"b""#);
        // a\\"b  ->  "a\\\\\"b"
        assert_eq!(quota_argomento("a\\\\\"b"), r#""a\\\\\"b""#);
    }

    #[test]
    fn barre_finali_con_spazio_raddoppiate() {
        assert_eq!(quota_argomento(r"trail \"), r#""trail \\""#);
        assert_eq!(
            quota_argomento(r"C:\Program Files\"),
            r#""C:\Program Files\\""#
        );
        assert_eq!(quota_argomento("trail \\\\"), r#""trail \\\\""#);
    }

    #[test]
    fn nome_cliente_complicato() {
        assert_eq!(
            quota_argomento(r#"Rossi "Bar" \ & C.\"#),
            r#""Rossi \"Bar\" \ & C.\\""#
        );
    }

    #[test]
    fn tab_e_a_capo_quotati() {
        assert_eq!(quota_argomento("a\tb"), "\"a\tb\"");
        assert_eq!(quota_argomento("a\nb"), "\"a\nb\"");
    }

    #[test]
    fn riga_unisce_con_spazio() {
        let args = vec![
            "-Comando".to_string(),
            "report".into(),
            "".into(),
            "a b".into(),
        ];
        assert_eq!(riga_di_comando(&args), r#"-Comando report "" "a b""#);
    }

    #[test]
    fn round_trip() {
        let args: Vec<String> = [
            "",
            "a b",
            "a\"b",
            "a\\\"b",
            "a\\\\\"b",
            "trail \\",
            "trail \\\\",
            r#"Rossi "Bar" \ & C.\"#,
            r"C:\Program Files\VM ClearCheck\motore\clearcheck.ps1",
            "\\",
            "\\\\",
            "\"",
            "\"\"",
            " ",
            "\t",
            "fine\\",
            "\\\"\\\"",
            "%PATH% & | < > ^ ' `$x`",
            "Caffè Àiello",
            "-Tecnico",
        ]
        .iter()
        .map(|s| s.to_string())
        .collect();
        assert_eq!(analizza(&riga_di_comando(&args)), args);
        for a in &args {
            assert_eq!(
                analizza(&quota_argomento(a)),
                vec![a.clone()],
                "argomento {a:?}"
            );
        }
    }
}
