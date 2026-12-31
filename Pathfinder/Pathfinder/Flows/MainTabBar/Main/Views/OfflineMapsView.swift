//
//  OfflineMapsView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct OfflineMapsView: View {
    @Bindable var viewModel: OfflineMapsViewModel
    let onSelect: (OfflineMapRegion) -> Void
    /// `false` while there is no map to take the area from.
    var isMapAvailable = true

    @State private var regionToDelete: OfflineMapRegion?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                downloadSection
                regionsSection
            }
            .accessibilityIdentifier("offlineMapsSheet")
            .navigationTitle(String(localized: "Offline maps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
            .task { await viewModel.load() }
            .onDisappear { viewModel.sheetClosed() }
            .confirmationDialog(
                String(localized: "Delete this offline map?"),
                isPresented: isConfirmingDeletion,
                titleVisibility: .visible,
                presenting: regionToDelete
            ) { region in
                Button(String(localized: "Delete"), role: .destructive) {
                    Task { await viewModel.delete(region) }
                }
            } message: { region in
                Text(region.name)
            }
        }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { regionToDelete != nil },
            set: { if !$0 { regionToDelete = nil } }
        )
    }

    private var downloadSection: some View {
        Section(String(localized: "Visible area")) {
            if let progress = viewModel.downloadProgress {
                ProgressView(value: progress) {
                    Text(String(localized: "Downloading"))
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
                Text(String(localized: "Keep the app open until the download finishes."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Cancel download"), role: .destructive) {
                    viewModel.cancelDownload()
                }
            } else {
                TextField(viewModel.defaultName, text: $viewModel.name)
                    .accessibilityLabel(String(localized: "Name"))
                if let area = viewModel.estimatedArea {
                    LabeledContent(String(localized: "Estimated area"), value: RouteFormatting.area(area))
                }
                if let problem = areaProblem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button(String(localized: "Download"), systemImage: "arrow.down.circle") {
                    viewModel.download()
                }
                .disabled(!isMapAvailable || !viewModel.canDownload)
                .accessibilityIdentifier("downloadAreaButton")
            }
            if let errorMessage = viewModel.errorMessage {
                errorLabel(errorMessage)
            }
        }
    }

    private var areaProblem: String? {
        isMapAvailable ? viewModel.areaProblem : String(localized: "The map is not available yet.")
    }

    private func errorLabel(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.red)
    }

    private var regionsSection: some View {
        Section(String(localized: "Downloaded")) {
            if let listError = viewModel.listErrorMessage {
                errorLabel(listError)
            } else if viewModel.regions.isEmpty {
                Text(String(localized: "No offline maps yet."))
                    .foregroundStyle(.secondary)
            }
            ForEach(viewModel.regions) { region in
                OfflineRegionRow(region: region) { onSelect(region) }
                    .swipeActions(allowsFullSwipe: false) {
                        Button(String(localized: "Delete"), systemImage: "trash") {
                            regionToDelete = region
                        }
                        .tint(.red)
                    }
            }
        }
    }
}

#Preview {
    OfflineMapsView(viewModel: OfflineMapsViewModel(), onSelect: { _ in })
}
