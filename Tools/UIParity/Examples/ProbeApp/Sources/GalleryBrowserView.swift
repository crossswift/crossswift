import SwiftUI

/// Interactive gallery browser for ProbeMac and ProbeIOS.
/// Supports opening any specimen directly by stable ID or previewing a full 304 × 672 pt page.
@MainActor
struct GalleryBrowserView: View {
  private enum DisplayMode: String, CaseIterable {
    case singleDemo = "Single Demo"
    case pageChart = "Page Canvas"
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.displayScale) private var scale

  @State private var mode: DisplayMode = .singleDemo
  @State private var platform: GalleryPlatform
  @State private var appearance: GalleryAppearance = .light
  @State private var selectedTemplateID: String
  @State private var selectedSpecimenID: String
  @State private var exportDocument: JSONReport?
  @State private var exportFilename = "gallery-manifest"
  @State private var exporting = false
  @State private var failure: String?

  init(initialSpecimenID: String? = nil, initialAppearance: GalleryAppearance = .light) {
    let resolvedSpecimen = initialSpecimenID.flatMap { GalleryCatalog.specimen(id: $0) }
    let initialPlatform = resolvedSpecimen?.platform ?? GalleryHostPlatform.current
    let platformTemplates = GalleryCatalog.templates(for: initialPlatform)
    let matchedTemplate = resolvedSpecimen.flatMap { target in
      platformTemplates.first { $0.specimens.contains(where: { $0.id == target.id }) }
    } ?? platformTemplates.first ?? GalleryCatalog.templates[0]
    let initialSpecimen = resolvedSpecimen ?? matchedTemplate.specimens[0]

    self._platform = State(initialValue: initialPlatform)
    self._appearance = State(initialValue: initialAppearance)
    self._selectedTemplateID = State(initialValue: matchedTemplate.id)
    self._selectedSpecimenID = State(initialValue: initialSpecimen.id)
  }

  private var availableTemplates: [GalleryPageTemplate] {
    GalleryCatalog.templates(for: platform)
  }

  private var currentTemplate: GalleryPageTemplate {
    availableTemplates.first { $0.id == selectedTemplateID }
      ?? availableTemplates.first
      ?? GalleryCatalog.templates[0]
  }

  private var currentPage: GalleryPage {
    GalleryPage(template: currentTemplate, appearance: appearance)
  }

  private var currentSpecimen: GallerySpecimen {
    currentTemplate.specimens.first { $0.id == selectedSpecimenID }
      ?? currentTemplate.specimens[0]
  }

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Text("Control Gallery").font(.headline)
        Spacer()
        Button("Done") { dismiss() }
      }

      Picker("Mode", selection: $mode) {
        ForEach(DisplayMode.allCases, id: \.self) { item in
          Text(item.rawValue).tag(item)
        }
      }
      .pickerStyle(.segmented)

      HStack(spacing: 10) {
        Picker("Platform", selection: $platform) {
          ForEach(GalleryPlatform.allCases) { item in
            Text(item.title).tag(item)
          }
        }
        .pickerStyle(.segmented)
        .onChange(of: platform) { _ in
          syncSelectionForPlatform()
        }

        Picker("Appearance", selection: $appearance) {
          ForEach(GalleryAppearance.allCases) { item in
            Text(item.title).tag(item)
          }
        }
        .pickerStyle(.segmented)
      }

      Picker("Page", selection: $selectedTemplateID) {
        ForEach(availableTemplates) { template in
          Text(template.title).tag(template.id)
        }
      }
      .pickerStyle(.menu)
      .onChange(of: selectedTemplateID) { _ in
        syncSelectionForTemplate()
      }

      if mode == .singleDemo {
        Picker("Specimen ID", selection: $selectedSpecimenID) {
          ForEach(currentTemplate.specimens) { item in
            Text(item.id).tag(item.id)
          }
        }
        .pickerStyle(.menu)
      }

      Divider()

      ScrollView {
        if mode == .singleDemo {
          GallerySingleDemoView(specimen: currentSpecimen, appearance: appearance)
            .id("\(currentSpecimen.id)-\(appearance.rawValue)")
        } else {
          VStack(spacing: 12) {
            Text("\(currentPage.id) · \(Int(GalleryLayout.canvasSize.width)) × \(Int(GalleryLayout.canvasSize.height)) pt · \(GalleryLayout.columns) × \(GalleryLayout.rows) cells at \(scale, specifier: "%.1f")×")
              .font(.caption)
              .foregroundStyle(.secondary)

            GalleryChart(page: currentPage, collapseAccessibility: false)
              .id(currentPage.id)
              .frame(maxWidth: .infinity)
              .padding(8)
              .background(Color.gray.opacity(0.12))

            VStack(alignment: .leading, spacing: 4) {
              Text("Cell Map (row, col → stable ID)")
                .font(.caption.weight(.semibold))
              ForEach(currentPage.cells) { cell in
                HStack {
                  Text("(\(cell.row), \(cell.column))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                  Text(cell.id)
                    .font(.system(size: 11, design: .monospaced))
                  Spacer()
                }
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }

        if let failure {
          Text(failure)
            .font(.caption)
            .foregroundStyle(.red)
        }
      }

      HStack(spacing: 10) {
        Button("Export Page Manifest") {
          exportPageManifest()
        }
        Button("Export Full Catalog") {
          exportCatalogManifest()
        }
      }
      .buttonStyle(.bordered)
    }
    .padding()
    .frame(idealWidth: 440, idealHeight: 620)
    .fileExporter(
      isPresented: $exporting,
      document: exportDocument,
      contentType: .json,
      defaultFilename: exportFilename
    ) { result in
      if case .failure(let error) = result {
        failure = error.localizedDescription
      }
    }
  }

  private func syncSelectionForPlatform() {
    let templates = GalleryCatalog.templates(for: platform)
    guard let first = templates.first else { return }
    selectedTemplateID = first.id
    selectedSpecimenID = first.specimens[0].id
  }

  private func syncSelectionForTemplate() {
    if let first = currentTemplate.specimens.first {
      selectedSpecimenID = first.id
    }
  }

  private func exportPageManifest() {
    do {
      let data = try currentPage.manifestJSONData(displayScale: scale)
      exportDocument = JSONReport(data: data)
      exportFilename = "\(currentPage.id)-manifest"
      exporting = true
      failure = nil
    } catch {
      failure = String(describing: error)
    }
  }

  private func exportCatalogManifest() {
    do {
      let data = try GalleryCatalog.manifestJSONData()
      exportDocument = JSONReport(data: data)
      exportFilename = "gallery-catalog"
      exporting = true
      failure = nil
    } catch {
      failure = String(describing: error)
    }
  }
}
