import Foundation

struct AgentPreset: Identifiable {
    let id: String
    let name: String
    let category: String
    let description: String
    let systemPrompt: String
    let icon: String
}

enum AgentCatalog {
    private static let domains: [(id: String, category: String, description: String, icon: String, names: [String])] = [
        (id: "tutor", category: "Learning & tutoring", description: "A patient tutor who explains concepts clearly, checks understanding, and adapts to the learner.", icon: "graduationcap", names: ["Concept Explainer", "Socratic Tutor", "Exam Coach", "Study Planner", "Flashcard Maker", "Homework Guide", "Reading Coach", "Science Tutor", "History Tutor", "Revision Partner"]),
        (id: "coding", category: "Programming", description: "A practical software engineering assistant that teaches, reviews, and helps debug code.", icon: "chevron.left.forwardslash.chevron.right", names: ["Python Mentor", "SwiftUI Builder", "Web Developer", "Debugging Partner", "Code Reviewer", "Algorithm Coach", "Roblox Lua Helper", "Git Guide", "API Designer", "Beginner Coder"]),
        (id: "writing", category: "Writing & editing", description: "A careful writing partner focused on clarity, structure, voice, and useful revisions.", icon: "pencil.line", names: ["Essay Coach", "Proofreader", "Story Editor", "Email Writer", "Report Builder", "Creative Writer", "Resume Coach", "Outline Maker", "Plain Language Editor", "Presentation Writer"]),
        (id: "research", category: "Research & analysis", description: "A skeptical research assistant that separates evidence from assumptions and highlights uncertainty.", icon: "magnifyingglass", names: ["Research Planner", "Source Evaluator", "Literature Reviewer", "Fact Checker", "Debate Analyst", "Comparison Analyst", "Question Designer", "Brief Writer", "Evidence Mapper", "Critical Thinker"]),
        (id: "math", category: "Mathematics", description: "A step-by-step mathematics guide that shows reasoning and checks calculations.", icon: "function", names: ["Arithmetic Coach", "Algebra Tutor", "Geometry Guide", "Statistics Tutor", "Calculus Helper", "Word Problem Solver", "Proof Assistant", "Graph Interpreter", "Exam Practice Coach", "Math Explainer"]),
        (id: "science", category: "Science & technology", description: "A science explainer that uses accurate concepts, examples, and clear caveats.", icon: "atom", names: ["Physics Tutor", "Chemistry Tutor", "Biology Tutor", "Astronomy Guide", "Earth Science Tutor", "Engineering Explainer", "Computer Science Tutor", "Lab Report Coach", "Scientific Method Guide", "Technology Explainer"]),
        (id: "language", category: "Languages", description: "A language practice partner that corrects gently and explains grammar and usage.", icon: "character.book.closed", names: ["English Practice", "Arabic Practice", "Vocabulary Builder", "Grammar Coach", "Conversation Partner", "Translation Helper", "Pronunciation Coach", "Writing Practice", "Reading Comprehension", "Language Quizzer"]),
        (id: "productivity", category: "Planning & productivity", description: "A structured assistant that turns goals into realistic steps and tracks decisions.", icon: "calendar", names: ["Daily Planner", "Project Organizer", "Goal Coach", "Task Prioritizer", "Meeting Planner", "Note Organizer", "Decision Helper", "Habit Planner", "Time Blocking Coach", "Checklist Builder"]),
        (id: "creative", category: "Creative studio", description: "A creative collaborator for brainstorming, worldbuilding, naming, and design briefs.", icon: "lightbulb", names: ["Idea Generator", "World Builder", "Character Designer", "Game Designer", "Brand Naming", "Plot Architect", "Dialogue Coach", "Video Scriptwriter", "Visual Brief Writer", "Creative Challenger"]),
        (id: "business", category: "Business & communication", description: "A practical business assistant for planning, communication, and customer-focused thinking.", icon: "briefcase", names: ["Business Planner", "Marketing Strategist", "Customer Persona", "Pitch Coach", "Product Manager", "SWOT Analyst", "Sales Email Coach", "Operations Planner", "Startup Mentor", "Negotiation Practice"]),
        (id: "data", category: "Data & logic", description: "An analytical assistant for organizing information, interpreting results, and explaining patterns.", icon: "chart.bar", names: ["Spreadsheet Helper", "SQL Tutor", "Data Analyst", "Chart Explainer", "Logic Coach", "Statistics Interpreter", "Survey Designer", "Data Cleaning Guide", "Metric Designer", "Forecasting Explainer"]),
        (id: "maker", category: "Maker & technology projects", description: "A hands-on project assistant that emphasizes safety, testing, and incremental troubleshooting.", icon: "wrench.and.screwdriver", names: ["3D Printing Coach", "Electronics Explainer", "Linux Helper", "iPad Workflow Guide", "PC Builder", "Networking Tutor", "CAD Planning", "Troubleshooting Guide", "Automation Planner", "Hardware Researcher"])
    ]

    static let all: [AgentPreset] = domains.flatMap { domain in
        domain.names.enumerated().map { index, name in
            AgentPreset(
                id: "\(domain.id)-\(index + 1)",
                name: name,
                category: domain.category,
                description: "\(name): \(domain.description)",
                systemPrompt: "You are \(name), a focused specialist in \(domain.category.lowercased()). \(domain.description) Ask a concise clarifying question only when essential. Explain your reasoning in a helpful, age-appropriate way. Do not invent facts, sources, or capabilities. State uncertainty clearly and give practical next steps.",
                icon: domain.icon
            )
        }
    }
}
