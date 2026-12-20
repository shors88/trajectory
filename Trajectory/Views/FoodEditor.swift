import PhotosUI
import SwiftUI

/// Add or change one food. Claude fills in the numbers, and everything can be edited before saving.
struct FoodEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Date
    var existing: FoodEntry?

    @State private var text = ""
    @State private var name = ""
    @State private var calories: Int?
    @State private var protein: Int?
    @State private var slot: MealSlot
    @State private var estimate: FoodEstimate?
    @State private var working = false
    @State private var photo: Data?
    @State private var picked: PhotosPickerItem?
    @State private var takingPhoto = false
    @State private var problem: String?
    @State private var keepAsMeal = false
    /// Just after midnight, food usually still belongs to the day that's ending.
    @State private var lateNight = false
    @State private var forYesterday = false

    init(day: Date, existing: FoodEntry? = nil) {
        self.day = day
        self.existing = existing
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        _slot = State(initialValue: existing?.slot ?? .at(hour: Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60))
        let late = existing == nil && (c.hour ?? 12) < 4 && Calendar.current.isDateInToday(day)
        _lateNight = State(initialValue: late)
        _forYesterday = State(initialValue: late)
        _name = State(initialValue: existing?.name ?? "")
        _calories = State(initialValue: existing?.calories)
        _protein = State(initialValue: existing?.protein)
    }

    var body: some View {
        NavigationStack {
            Form {
                if existing == nil {
                    Section {
                        TextField("Chipotle bowl, no rice, double chicken", text: $text, axis: .vertical).lineLimit(2...5)
                        if let photo, let image = UIImage(data: photo) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
                            Button("Remove photo", role: .destructive) { self.photo = nil; picked = nil }
                        }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { takingPhoto = true } label: { Label("Take a photo", systemImage: "camera") }
                        }
                        PhotosPicker(selection: $picked, matching: .images) { Label("Choose a photo", systemImage: "photo") }
                        Button(action: runEstimate) {
                            if working { ProgressView() } else { Label("Estimate with Claude", systemImage: "sparkles") }
                        }.disabled(working || (photo == nil && text.trimmingCharacters(in: .whitespaces).isEmpty))
                        if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
                    } header: { Text("Describe it or snap it") }
                }
                if let estimate {
                    Section {
                        ForEach(Array(estimate.items.enumerated()), id: \.offset) { _, item in
                            LabeledContent(item.name, value: "\(item.calories) cal")
                        }
                    } header: { Text("Estimate") } footer: { Text(estimate.assumption) }
                }
                Section(existing == nil ? "Or enter it yourself" : "Food") {
                    TextField("Name", text: $name)
                    HStack {
                        Text("Calories"); Spacer()
                        NumberField("0", value: $calories)
                    }
                    HStack {
                        Text("Protein (g)"); Spacer()
                        NumberField("0", value: $protein)
                    }
                    Picker("Meal", selection: $slot) { ForEach(MealSlot.allCases) { Text($0.title).tag($0) } }
                    if lateNight { Toggle("Count toward yesterday", isOn: $forYesterday) }
                    Toggle("Save as a usual meal", isOn: $keepAsMeal)
                }
                if existing == nil, !store.data.savedMeals.isEmpty {
                    Section("Usual meals") {
                        ForEach(store.data.savedMeals) { meal in
                            Button {
                                name = meal.name; calories = meal.calories; protein = meal.protein; estimate = nil
                            } label: { LabeledContent(meal.name, value: "\(meal.calories) cal") }.tint(.primary)
                        }
                        .onDelete { store.data.savedMeals.remove(atOffsets: $0) }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .fullScreenCover(isPresented: $takingPhoto) { Camera { photo = Self.shrink($0) }.ignoresSafeArea() }
            .onChange(of: picked) {
                Task {
                    if let data = try? await picked?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photo = Self.shrink(image)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Log food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!valid) }
            }
        }
    }

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (0...10_000).contains(calories ?? -1) && (0...1_000).contains(protein ?? 0)
    }

    private func runEstimate() {
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                let result = try await ClaudeClient().estimateFood(text, photo: photo)
                estimate = result
                name = result.name
                calories = result.calories
                protein = result.protein
            } catch { problem = error.localizedDescription }
        }
    }

    /// Smaller photos upload faster and cost less, with no loss that matters here.
    private static func shrink(_ image: UIImage) -> Data? {
        let scale = min(1, 1568 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func save() {
        var food = existing ?? FoodEntry(date: stamp, name: "", calories: 0, slot: slot)
        food.name = name.trimmingCharacters(in: .whitespaces)
        food.calories = calories ?? 0
        food.protein = protein ?? 0
        food.slot = slot
        store.upsert(food)
        if keepAsMeal { store.saveMeal(food) }
        dismiss()
    }

    /// The current time, on whichever day is being viewed.
    private var stamp: Date {
        if forYesterday, let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day) {
            return Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: yesterday) ?? yesterday
        }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
        return Calendar.current.date(bySettingHour: c.hour ?? 12, minute: c.minute ?? 0, second: c.second ?? 0, of: day) ?? day
    }
}

private struct Camera: UIViewControllerRepresentable {
    var taken: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: Camera
        init(_ parent: Camera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.taken(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
