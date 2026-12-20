//! `Hams --demo` opens a throwaway library of sample notes, for screenshots
//! (so nobody's real notes end up in them).
use crate::models::*;
use crate::store::Store;

fn note(title: &str, hours_ago: f64, mins: f64, kind: Kind, template: Template, folder: &str, summary: &str, notes: &str) -> Session {
    Session {
        id: uuid::Uuid::new_v4().to_string(), mode: "notes".into(), title: title.into(),
        date: now() - hours_ago * 3600.0, duration: mins * 60.0, kind, template, language: "en".into(),
        folder: folder.into(), summary: summary.into(), enhanced_notes: notes.into(), ..Default::default()
    }
}

pub fn seed(store: &Store) {
    let mut bio = note("Cellular Respiration: Glycolysis to the Krebs Cycle", 1.2, 52.0, Kind::Classroom, Template::Lecture, "BIO 201",
        "How cells turn glucose into ATP: glycolysis in the cytoplasm, the Krebs cycle in the mitochondrial matrix, and the electron transport chain, which makes most of the energy. The professor flagged net ATP per glucose as an exam question.",
        "## Overview\n- Cellular respiration converts **glucose + O₂ → CO₂ + H₂O + ATP**.\n- Three stages, each in a different part of the cell.\n\n## 1. Glycolysis\n- Happens in the **cytoplasm**, no oxygen needed.\n- Glucose (6C) is split into **2 pyruvate** (3C).\n- Net yield: **2 ATP** and **2 NADH**.\n\n## 2. Krebs cycle (citric acid cycle)\n- Happens in the **mitochondrial matrix**.\n- Pyruvate → acetyl-CoA, which enters the cycle.\n- Each turn releases **2 CO₂** and makes 3 NADH, 1 FADH₂ and 1 ATP.\n\n## 3. Electron transport chain\n- On the **inner mitochondrial membrane**.\n- NADH and FADH₂ drop off electrons; the energy pumps H⁺ ions.\n- ATP synthase uses the gradient to make **~34 ATP**. Oxygen is the final electron acceptor.\n\n## ★ Exam focus\n> Net ATP per glucose is about **36–38 ATP**. Know where each stage happens.\n\n## Action items\n- [ ] Read chapter 9.2–9.4 before Thursday\n- [ ] Problem set 4 due Friday");
    bio.user_notes = "glycolysis - cytoplasm, 2 ATP\n★ 14:05 exam: net ATP per glucose\nkrebs → mitochondria matrix\nETC = most ATP".into();
    bio.key_points = vec!["Glycolysis: cytoplasm, 2 ATP".into(), "Krebs: matrix, CO₂ released".into(), "ETC makes most ATP".into()];
    bio.action_items = vec!["Read chapter 9.2–9.4".into(), "Problem set 4 due Friday".into()];
    bio.flashcards = [
        ("Where does glycolysis happen?", "In the cytoplasm."),
        ("What is the net ATP from glycolysis?", "2 ATP (plus 2 NADH)."),
        ("Where does the Krebs cycle take place?", "In the mitochondrial matrix."),
        ("What is the final electron acceptor in the ETC?", "Oxygen."),
        ("About how much ATP does one glucose produce?", "About 36–38 ATP."),
        ("Which enzyme makes ATP using the H⁺ gradient?", "ATP synthase."),
    ].iter().map(|(q, a)| Flashcard { question: q.to_string(), answer: a.to_string() }).collect();
    bio.segments = vec![
        Segment { speaker: "Them".into(), text: "Okay everyone, today we're following one glucose molecule all the way to ATP.".into(), time: 12.0 },
        Segment { speaker: "Them".into(), text: "Step one is glycolysis, and it happens right in the cytoplasm.".into(), time: 41.0 },
        Segment { speaker: "Them".into(), text: "Write this down, because the net ATP per glucose will be on the exam.".into(), time: 845.0 },
    ];
    let bio2 = note("Photosynthesis: Light Reactions and the Calvin Cycle", 49.0, 48.0, Kind::Classroom, Template::Lecture, "BIO 201",
        "Light reactions in the thylakoids make ATP and NADPH; the Calvin cycle in the stroma uses them to fix CO₂ into sugar.",
        "## Light reactions\n- In the **thylakoid membranes**.\n\n## Calvin cycle\n- In the **stroma**.");
    let econ = note("Supply, Demand and Market Equilibrium", 26.0, 75.0, Kind::Classroom, Template::Lecture, "ECON 101",
        "Prices settle where the quantity buyers want equals the quantity sellers offer. Shifts in either curve move the equilibrium.",
        "## Equilibrium\n- Where supply meets demand.");
    let call = note("Capstone Project Sync", 5.0, 31.0, Kind::Call, Template::Meeting, "",
        "Agreed to ship the prototype demo next Wednesday. Sara owns the dataset, Omar the slides.", "## Decisions\n- Demo next Wednesday.");
    let mut interview = note("Practice Interview: Software Engineer Intern", 28.0, 22.0, Kind::Interview, Template::Interview, "",
        "Behavioral practice. Strong STAR structure on the teamwork story; the conflict answer needs a measurable result.", "## Feedback\n- Use STAR.");
    interview.mode = "copilot".into();
    interview.exchanges = vec![Exchange {
        question: "Tell me about a time you disagreed with a teammate.".into(),
        answer: "- **Situation:** capstone team split on the database choice\n- **Action:** set up a 1-day spike to compare both\n- **Result:** picked Postgres with data, shipped a week early".into(),
        time: 95.0,
    }];
    let mut fr = note("Histoire : La Révolution française", 74.0, 60.0, Kind::Classroom, Template::Lecture, "HIST 210",
        "Les causes de 1789 : crise financière, idées des Lumières et inégalités entre les trois ordres.", "## Causes\n- Crise financière.");
    fr.language = "fr".into();
    for s in [bio, bio2, econ, call, interview, fr] { store.save(&s); }
}
