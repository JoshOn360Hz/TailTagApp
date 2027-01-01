//
//  SpottingDetailView.swift
//  TailTag
//
//  Created by Josh Mansfield on 25/06/2025.
//

import AppIntents
import SwiftUI

struct SpottingDetailView: View {
    let entry: SpottingEntry
    @State private var loaded: SpottingEntry?
    private var current: SpottingEntry { loaded ?? entry }
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var spottingStore: SpottingStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SpottingEntry?
    @State private var showingDeleteAlert = false
    
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 0) {
                    // Photo Gallery with TabView
                    TabView {
                        ForEach(Array((current.photos.isEmpty ? [Data()] : current.photos).enumerated()), id: \.offset) { index, photoData in
                            if let uiImage = UIImage(data: photoData), !photoData.isEmpty {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxHeight: 300)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                // Placeholder with gradient
                                LinearGradient(
                                    colors: [appSettings.accentColor.opacity(0.3), appSettings.accentColor.opacity(0.6)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                .frame(height: 200)
                                .overlay {
                                    Image(systemName: "airplane")
                                        .font(.system(size: 60))
                                        .foregroundStyle(.white.opacity(0.7))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                    .tabViewStyle(.page)
                    .frame(height: 320)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    
                    // Details List
                    VStack(spacing: 0) {
                        // Registration
                        DetailRowView(
                            icon: "airplane",
                            title: "Registration",
                            value: current.registration,
                            iconColor: appSettings.accentColor
                        )
                        
                        Divider()
                            .padding(.leading, 60)
                        
                        // Airline
                        DetailRowView(
                            icon: "building.2",
                            title: "Airline",
                            value: current.airline,
                            iconColor: appSettings.accentColor
                        )
                        
                        Divider()
                            .padding(.leading, 60)
                        
                        // Location
                        DetailRowView(
                            icon: "location",
                            title: "Location",
                            value: current.location,
                            iconColor: appSettings.accentColor
                        )
                        
                        if let aircraftType = current.aircraftType, !aircraftType.isEmpty {
                            Divider()
                                .padding(.leading, 60)
                            
                            DetailRowView(
                                icon: "airplane.departure",
                                title: "Aircraft Type",
                                value: aircraftType,
                                iconColor: appSettings.accentColor
                            )
                        }
                        
                        Divider()
                            .padding(.leading, 60)
                        
                        // Date & Time
                        DetailRowView(
                            icon: "calendar",
                            title: "Spotted",
                            value: DateFormatter.spottingDetail.string(from: current.timestamp),
                            iconColor: appSettings.accentColor
                        )
                        
                        if let notes = current.notes, !notes.isEmpty {
                            Divider()
                                .padding(.leading, 60)
                            
                            DetailRowView(
                                icon: "note.text",
                                title: "Notes",
                                value: notes,
                                iconColor: appSettings.accentColor,
                                isMultiline: true
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Aircraft Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            editing = loaded
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }

                        Button(role: .destructive) {
                            showingDeleteAlert = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .disabled(!spottingStore.ready || loaded == nil)
                }
            }
        }
        .libraryAlert($errorMessage)
        .task(id: spottingStore.revision) {
            do {
                let full = try await spottingStore.detail(for: entry.id)
                if !Task.isCancelled { loaded = full }
            } catch LibraryError.missingRecord {
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
        .sheet(item: $editing) { original in
            EditSpottingView(spotting: original)
        }
        .alert("Delete Spotting", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                do {
                    try spottingStore.deleteSpotting(current)
                    dismiss()
                } catch { errorMessage = error.localizedDescription }
            }
        } message: {
            Text("This will permanently delete this spotting. This action cannot be undone.")
        }
        .userActivity("com.Josh.TailTag.viewingSpotting", element: TailTagSpottingEntity(entry: entry)) { spottingEntity, activity in
            activity.title = "Viewing \(current.registration)"
            if #available(iOS 18.2, *) {
                activity.appEntityIdentifier = EntityIdentifier(for: spottingEntity)
            }
        }
    }
}

struct DetailRowView: View {
    let icon: String
    let title: String
    let value: String
    let iconColor: Color
    var isMultiline: Bool = false
    
    var body: some View {
        HStack(alignment: isMultiline ? .top : .center, spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(iconColor)
                .frame(width: 24)
                .padding(.top, isMultiline ? 2 : 0)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Text(value)
                    .font(.body)
                    .fontWeight(.medium)
                    .multilineTextAlignment(.leading)
            }
            
            Spacer()
        }
        .padding(.vertical, 12)
    }
}
