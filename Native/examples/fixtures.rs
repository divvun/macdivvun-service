//! Writes the archives in `Tests/Fixtures` that the service's tests open. Run
//! it from `Native/`:
//!
//!     cargo run --example fixtures
//!
//! - `speller.drb`: marked as a speller. Its `speller` pipeline knows the words
//!   of [`WORDS`]; so does its default one.
//! - `broken-grammar.drb`: not marked. Its `speller` is the same, and its
//!   default pipeline names a grammar it does not have, so does not load.
//! - `old.bhfst`: a speller from before the proofing bundles, which knows the
//!   words of [`OLD_WORDS`].

use std::path::{Path, PathBuf};

use box_format::{BoxFileWriter, BoxPath, Compression, CompressionConfig};
use serde_json::{Value, json};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
type Member = (String, Vec<u8>);

const WORDS: [&str; 4] = ["mun", "lean", "čáhci", "giella"];
const OLD_WORDS: [&str; 2] = ["mun", "boares"];

/// An arc: its input and output symbols, the state it goes to, and its weight.
type Arc = (u16, u16, u32, f32);
/// A state: its weight if it is final, and its arcs, by input symbol.
type State = (Option<f32>, Vec<Arc>);

struct Alphabet(Vec<char>);

impl Alphabet {
    fn of(words: &[&str]) -> Self {
        let mut letters: Vec<char> = words.concat().chars().collect();
        letters.sort();
        letters.dedup();
        Self(letters)
    }

    /// Symbol 0 is epsilon.
    fn symbol(&self, letter: char) -> u16 {
        1 + self.0.iter().position(|l| *l == letter).unwrap() as u16
    }

    fn accepting(&self, words: &[&str]) -> Vec<State> {
        let mut states: Vec<State> = vec![(None, vec![])];
        for word in words {
            let mut at = 0;
            for letter in word.chars() {
                let symbol = self.symbol(letter);
                at = match states[at].1.iter().find(|arc| arc.0 == symbol) {
                    Some(arc) => arc.2 as usize,
                    None => {
                        let next = states.len();
                        states.push((None, vec![]));
                        states[at].1.push((symbol, symbol, next as u32, 0.0));
                        next
                    }
                };
            }
            states[at].0 = Some(0.0);
        }
        states
    }

    /// Any letter may stay as it is, or become any other.
    fn mistyping(&self) -> Vec<State> {
        let symbols = 1..=self.0.len() as u16;
        let arcs = symbols
            .clone()
            .flat_map(|from| {
                symbols
                    .clone()
                    .map(move |to| (from, to, 0, if from == to { 0.0 } else { 5.0 }))
            })
            .collect();
        vec![(Some(0.0), arcs)]
    }

    /// The three files of a THFST transducer, in the folder `name`.
    fn thfst(&self, name: &str, states: &[State]) -> Vec<Member> {
        const TARGET_TABLE: u32 = 0x8000_0000;
        let symbols = self.0.len() as u32 + 1;
        let width = symbols + 1;
        let (mut index, mut transition, mut arcs) = (Vec::new(), Vec::new(), 0);
        let mut entry = |symbol: u16, target: u32| {
            index.extend(symbol.to_le_bytes());
            index.extend(0u16.to_le_bytes());
            index.extend(target.to_le_bytes());
        };
        for (weight, out) in states {
            entry(0xFFFF, weight.map_or(u32::MAX, f32::to_bits));
            for symbol in 0..symbols as u16 {
                match out.iter().position(|arc| arc.0 == symbol) {
                    Some(at) => entry(symbol, TARGET_TABLE + arcs + at as u32),
                    None => entry(0xFFFF, u32::MAX),
                }
            }
            let mut arc = |input: u16, output: u16, target: u32, weight: f32| {
                transition.extend(input.to_le_bytes());
                transition.extend(output.to_le_bytes());
                transition.extend(target.to_le_bytes());
                transition.extend(weight.to_bits().to_le_bytes());
            };
            for (input, output, target, weight) in out {
                arc(*input, *output, target * width, *weight);
            }
            // Arcs on a symbol are read until one on another symbol comes, so
            // the next state's have to be kept apart from this one's.
            arc(0xFFFF, 0xFFFF, u32::MAX, 0.0);
            arcs += out.len() as u32 + 1;
        }
        let mut table = vec!["@_EPSILON_SYMBOL_@".to_string()];
        table.extend(self.0.iter().map(char::to_string));
        let alphabet = json!({
            "key_table": table,
            "initial_symbol_count": symbols,
            "flag_state_size": 0,
            "length": symbols,
            "string_to_symbol": self.0.iter()
                .map(|l| (l.to_string(), json!(self.symbol(*l))))
                .collect::<serde_json::Map<_, _>>(),
            "operations": {},
            "identity_symbol": null,
            "unknown_symbol": null,
        });
        vec![
            (
                format!("{name}/alphabet"),
                alphabet.to_string().into_bytes(),
            ),
            (format!("{name}/index"), index),
            (format!("{name}/transition"), transition),
        ]
    }
}

fn models(words: &[&str]) -> Vec<Member> {
    let alphabet = Alphabet::of(words);
    let mut members = alphabet.thfst("acceptor.default.thfst", &alphabet.accepting(words));
    members.extend(alphabet.thfst("errmodel.default.thfst", &alphabet.mistyping()));
    members
}

/// A pipeline of one command.
fn pipeline(id: &str, module: &str, command: &str, args: Value) -> Value {
    json!({
        "entry": { "value_type": "string" },
        "output": { "ref": id },
        "commands": { id: {
            "module": module,
            "command": command,
            "args": args,
            "input": { "ref": "#/entry" },
            "returns": "json",
        } },
    })
}

fn speller() -> Value {
    let args = json!({
        "lexicon_path": { "type": "path", "value": "acceptor.default.thfst" },
        "mutator_path": { "type": "path", "value": "errmodel.default.thfst" },
    });
    pipeline("speller", "spell", "suggest", args)
}

fn broken_grammar() -> Value {
    let args = json!({ "model_path": { "type": "path", "value": "absent.bin" } });
    pipeline("gramcheck", "cg3", "vislcg3", args)
}

fn bundle(default: Value) -> Vec<Member> {
    let pipelines = json!({
        "version": 1,
        "default": "default",
        "pipelines": { "default": default, "speller": speller() },
    });
    let mut members = vec![("pipeline.json".into(), pipelines.to_string().into_bytes())];
    members.extend(models(&WORDS));
    members
}

async fn write(path: PathBuf, members: Vec<Member>, attributes: &[(&str, &str)]) -> Result<()> {
    let _ = std::fs::remove_file(&path);
    let mut archive = BoxFileWriter::create_with_alignment(&path, 16).await?;
    for (name, data) in members {
        let name = BoxPath::new(&name)?;
        if let Some(parent) = name.parent() {
            archive.mkdir_all(parent, Default::default())?;
        }
        let stored = CompressionConfig::new(Compression::Stored);
        archive
            .insert(
                &stored,
                name,
                &mut std::io::Cursor::new(data),
                Default::default(),
            )
            .await?;
    }
    for (key, value) in attributes {
        archive.set_file_attr(key, value.as_bytes().to_vec().into())?;
    }
    archive.finish().await?;
    Ok(())
}

#[tokio::main]
async fn main() -> Result<()> {
    let fixtures = Path::new(env!("CARGO_MANIFEST_DIR")).join("../Tests/Fixtures");
    std::fs::create_dir_all(&fixtures)?;
    let marked = [("drb.type", "spellcheck")];
    write(fixtures.join("speller.drb"), bundle(speller()), &marked).await?;
    write(
        fixtures.join("broken-grammar.drb"),
        bundle(broken_grammar()),
        &[],
    )
    .await?;
    write(fixtures.join("old.bhfst"), models(&OLD_WORDS), &[]).await
}
