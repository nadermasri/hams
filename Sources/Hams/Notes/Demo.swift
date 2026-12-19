import Foundation
import SwiftData

/// `Hams --demo` opens a separate, throwaway library filled with sample notes,
/// used for README screenshots so nobody's real notes end up in them.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    static var storeURL: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("HamsDemo", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("Demo.store")
    }

    @MainActor
    static func seed(_ context: ModelContext) {
        let now = Date()
        func at(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }

        // 1. A biology lecture with enhanced notes and flashcards.
        let bio = Session(mode: .notes, kind: .classroom, language: "en-US")
        bio.title = "Cellular Respiration: Glycolysis to the Krebs Cycle"
        bio.date = at(1.2)
        bio.duration = 52 * 60
        bio.folder = "BIO 201"
        bio.template = .lecture
        bio.userNotes = "glycolysis - cytoplasm, 2 ATP\n★ 14:05 exam: net ATP per glucose\nkrebs → mitochondria matrix\nETC = most ATP"
        bio.summary = "How cells turn glucose into ATP: glycolysis in the cytoplasm, the Krebs cycle in the mitochondrial matrix, and the electron transport chain, which makes most of the energy. The professor flagged net ATP per glucose as an exam question."
        bio.enhancedNotes = """
        ## Overview
        - Cellular respiration converts **glucose + O₂ → CO₂ + H₂O + ATP**.
        - Three stages, each in a different part of the cell.

        ## 1. Glycolysis
        - Happens in the **cytoplasm**, no oxygen needed.
        - Glucose (6C) is split into **2 pyruvate** (3C).
        - Net yield: **2 ATP** and **2 NADH**.

        ## 2. Krebs cycle (citric acid cycle)
        - Happens in the **mitochondrial matrix**.
        - Pyruvate → acetyl-CoA, which enters the cycle.
        - Each turn releases **2 CO₂** and makes 3 NADH, 1 FADH₂ and 1 ATP.

        ## 3. Electron transport chain
        - On the **inner mitochondrial membrane**.
        - NADH and FADH₂ drop off electrons; the energy pumps H⁺ ions.
        - ATP synthase uses the gradient to make **~34 ATP**. Oxygen is the final electron acceptor.

        ## ★ Exam focus
        > Net ATP per glucose is about **36–38 ATP**. Know where each stage happens.

        ## Action items
        - [ ] Read chapter 9.2–9.4 before Thursday
        - [ ] Problem set 4 due Friday
        """
        bio.keyPoints = ["Glycolysis: cytoplasm, 2 ATP", "Krebs: matrix, CO₂ released", "ETC makes most ATP"]
        bio.actionItems = ["Read chapter 9.2–9.4", "Problem set 4 due Friday"]
        bio.flashcards = [
            Flashcard(question: "Where does glycolysis happen?", answer: "In the cytoplasm."),
            Flashcard(question: "What is the net ATP from glycolysis?", answer: "2 ATP (plus 2 NADH)."),
            Flashcard(question: "Where does the Krebs cycle take place?", answer: "In the mitochondrial matrix."),
            Flashcard(question: "What is the final electron acceptor in the ETC?", answer: "Oxygen."),
            Flashcard(question: "About how much ATP does one glucose produce?", answer: "About 36–38 ATP."),
            Flashcard(question: "Which enzyme makes ATP using the H⁺ gradient?", answer: "ATP synthase."),
        ]
        bio.segments = [
            Segment(speaker: .them, text: "Okay everyone, today we're following one glucose molecule all the way to ATP.", time: 12),
            Segment(speaker: .them, text: "Step one is glycolysis, and it happens right in the cytoplasm.", time: 41),
            Segment(speaker: .them, text: "Write this down, because the net ATP per glucose will be on the exam.", time: 845),
        ]

        // 2. A second class in the same course.
        let bio2 = Session(mode: .notes, kind: .classroom, language: "en-US")
        bio2.title = "Photosynthesis: Light Reactions and the Calvin Cycle"
        bio2.date = at(49)
        bio2.duration = 48 * 60
        bio2.folder = "BIO 201"
        bio2.template = .lecture
        bio2.summary = "Light reactions in the thylakoids make ATP and NADPH; the Calvin cycle in the stroma uses them to fix CO₂ into sugar."
        bio2.enhancedNotes = "## Light reactions\n- In the **thylakoid membranes**.\n\n## Calvin cycle\n- In the **stroma**."

        // 3. An economics class.
        let econ = Session(mode: .notes, kind: .classroom, language: "en-US")
        econ.title = "Supply, Demand and Market Equilibrium"
        econ.date = at(26)
        econ.duration = 75 * 60
        econ.folder = "ECON 101"
        econ.template = .lecture
        econ.summary = "Prices settle where the quantity buyers want equals the quantity sellers offer. Shifts in either curve move the equilibrium."
        econ.enhancedNotes = "## Equilibrium\n- Where supply meets demand."

        // 4. A team call.
        let call = Session(mode: .notes, kind: .call, language: "en-US")
        call.title = "Capstone Project Sync"
        call.date = at(5)
        call.duration = 31 * 60
        call.template = .meeting
        call.summary = "Agreed to ship the prototype demo next Wednesday. Sara owns the dataset, Omar the slides."
        call.enhancedNotes = "## Decisions\n- Demo next Wednesday."

        // 5. A practice interview.
        let interview = Session(mode: .copilot, kind: .interview, language: "en-US")
        interview.title = "Practice Interview: Software Engineer Intern"
        interview.date = at(28)
        interview.duration = 22 * 60
        interview.template = .interview
        interview.summary = "Behavioral practice. Strong STAR structure on the teamwork story; the conflict answer needs a measurable result."
        interview.enhancedNotes = "## Feedback\n- Use STAR."
        interview.exchanges = [
            CopilotExchange(question: "Tell me about a time you disagreed with a teammate.",
                            answer: "- **Situation:** capstone team split on the database choice\n- **Action:** set up a 1-day spike to compare both\n- **Result:** picked Postgres with data, shipped a week early",
                            time: 95),
        ]

        // 6. A French class.
        let fr = Session(mode: .notes, kind: .classroom, language: "fr-FR")
        fr.title = "Histoire : La Révolution française"
        fr.date = at(74)
        fr.duration = 60 * 60
        fr.folder = "HIST 210"
        fr.template = .lecture
        fr.summary = "Les causes de 1789 : crise financière, idées des Lumières et inégalités entre les trois ordres."
        fr.enhancedNotes = "## Causes\n- Crise financière."

        for s in [bio, bio2, econ, call, interview, fr] { context.insert(s) }
        try? context.save()
    }
}
