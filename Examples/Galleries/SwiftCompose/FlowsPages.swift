import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 2: Flows (Multi-Level Projects, Validated Form, Interactive Queue)

  @ComposeBuilder
  func flowsTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    let isDrilledIntoProjects =
      state.flowsSubpage == .projects && state.selectedProjectID != nil

    M3Column(
      verticalSpacing: 0,
      modifier: .empty.fillMaxSize()
    ) {
      if !isDrilledIntoProjects {
        M3Box(
          modifier: .empty
            .fillMaxWidth()
            .padding(horizontal: 16, vertical: 8)
        ) {
          M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
            for subpage in FlowsSubpage.allCases {
              M3SegmentedButton(
                selected: state.flowsSubpage == subpage,
                label: subpage.label
              ) {
                state.flowsSubpage = subpage
              }
            }
          }
        }
      }

      M3Box(modifier: .empty.fillMaxWidth().weight(1.0)) {
        switch state.flowsSubpage {
        case .projects:
          if let project = state.activeProject, let release = state.activeRelease {
            releaseSubtasksPage(project: project, release: release, palette: palette)
          } else if let project = state.activeProject {
            projectReleasesPage(project: project, palette: palette)
          } else {
            projectsRootPage(palette: palette)
          }
        case .form:
          validatedReleaseFormPage(palette: palette)
        case .queue:
          interactiveQueuePage(palette: palette)
        }
      }
    }
  }

  // MARK: - Flow 1: Multi-Level Projects -> Release -> Subtask

  @ComposeBuilder
  private func projectsRootPage(palette: MaterialColorPalette) -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 8)
    ) {
      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth().padding(14)
        ) {
          tonalIconBadge(
            svgPath: PhosphorIcons.folder,
            bg: palette.primaryContainer,
            fg: palette.onPrimaryContainer
          )
          M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            M3Text("3-Level Drill-Down Flow", fontSize: 15, fontWeight: .semiBold)
            M3Text(
              "Projects › Releases › Subtasks with native M3TopAppBar back navigation.",
              fontSize: 12,
              color: palette.onSurfaceVariant
            )
          }
        }
      }
      .key("flow-projects-intro")

      sectionHeader("Active Projects (\(state.projects.count))", palette: palette)
        .key("flow-projects-header")

      for project in state.projects {
        let totalTasks = project.releases.reduce(0) { $0 + $1.subtasks.count }
        let doneTasks = project.releases.reduce(0) { acc, r in
          acc + r.subtasks.filter { $0.done }.count
        }
        let progress = totalTasks > 0 ? Double(doneTasks) / Double(totalTasks) : 0.0

        M3Card(
          variant: .outlined,
          onClick: {
            state.selectedProjectID = project.id
            state.selectedReleaseID = nil
          },
          modifier: .empty.fillMaxWidth()
        ) {
          M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
            M3Row(
              horizontalSpacing: 10,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text(project.name, fontSize: 16, fontWeight: .semiBold)
                M3Text(
                  "\(project.lead) · \(project.releases.count) release\(project.releases.count == 1 ? "" : "s")",
                  fontSize: 12,
                  color: palette.onSurfaceVariant
                )
              }
              M3Badge(
                text: project.badge,
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
              M3VectorIcon(
                svgPath: PhosphorIcons.chevronRight,
                size: 18,
                fillColor: palette.onSurfaceVariant,
                fillCurrentContent: false,
                contentDescription: "Open Project"
              )
            }
            M3LinearProgressIndicator(progress: progress, modifier: .empty.fillMaxWidth())
            M3Text(
              "\(doneTasks) of \(totalTasks) checklist items verified",
              fontSize: 12,
              color: palette.onSurfaceVariant
            )
          }
        }
        .key("flow-proj-\(project.id)")
      }

      M3Spacer(height: 16).key("flow-projects-spacer")
    }
  }

  @ComposeBuilder
  private func projectReleasesPage(
    project: GalleryProject,
    palette: MaterialColorPalette
  ) -> any ComposeElement {
    M3LazyColumn(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
    ) {
      statusPill(
        "Projects › \(project.name)",
        bg: palette.secondaryContainer,
        fg: palette.onSecondaryContainer
      )
      .key("flow-rel-breadcrumb")

      sectionHeader("Releases (\(project.releases.count))", palette: palette)
        .key("flow-rel-header")

      for release in project.releases {
        let pct = Int((release.completionFraction * 100.0).rounded())
        M3Card(
          variant: .outlined,
          onClick: {
            state.selectedReleaseID = release.id
          },
          modifier: .empty.fillMaxWidth()
        ) {
          M3Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
            M3Row(
              horizontalSpacing: 10,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text("\(release.version) (\(release.channel))", fontSize: 16, fontWeight: .semiBold)
                M3Text(release.summary, fontSize: 12, color: palette.onSurfaceVariant)
              }
              M3Badge(
                text: "\(pct)%",
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
              M3VectorIcon(
                svgPath: PhosphorIcons.chevronRight,
                size: 18,
                fillColor: palette.onSurfaceVariant,
                fillCurrentContent: false,
                contentDescription: "Open Subtasks"
              )
            }
            M3LinearProgressIndicator(
              progress: release.completionFraction,
              modifier: .empty.fillMaxWidth()
            )
          }
        }
        .key("flow-rel-\(release.id)")
      }

      M3Spacer(height: 16).key("flow-rel-spacer")
    }
  }

  @ComposeBuilder
  private func releaseSubtasksPage(
    project: GalleryProject,
    release: ProjectRelease,
    palette: MaterialColorPalette
  ) -> any ComposeElement {
    let pct = Int((release.completionFraction * 100.0).rounded())
    M3LazyColumn(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
    ) {
      statusPill(
        "Projects › \(project.name) › \(release.version)",
        bg: palette.secondaryContainer,
        fg: palette.onSecondaryContainer
      )
      .key("flow-sub-breadcrumb")

      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(14)) {
          M3Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
            M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
              M3Text("Release Readiness", fontSize: 15, fontWeight: .semiBold)
              M3Text(release.summary, fontSize: 12, color: palette.onSurfaceVariant)
            }
            M3CircularProgressIndicator(progress: release.completionFraction, strokeWidth: 3.5)
          }
          M3LinearProgressIndicator(
            progress: release.completionFraction,
            modifier: .empty.fillMaxWidth()
          )
          M3Text("\(pct)% complete", fontSize: 12, fontWeight: .medium, color: palette.primary)
        }
      }
      .key("flow-sub-progress")

      sectionHeader("Subtasks", palette: palette).key("flow-sub-header")

      M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
        M3Column(verticalSpacing: 0, modifier: .empty.fillMaxWidth().padding(vertical: 4)) {
          for (idx, subtask) in release.subtasks.enumerated() {
            if idx > 0 {
              M3HorizontalDivider(color: palette.outlineVariant)
            }
            M3Row(
              horizontalSpacing: 10,
              verticalAlignment: .centerVertically,
              modifier: .empty
                .fillMaxWidth()
                .clickable {
                  state.toggleSubtask(
                    projectID: project.id,
                    releaseID: release.id,
                    subtaskID: subtask.id
                  )
                }
                .padding(horizontal: 10, vertical: 8)
            ) {
              M3Checkbox(checked: subtask.done) { _ in
                state.toggleSubtask(
                  projectID: project.id,
                  releaseID: release.id,
                  subtaskID: subtask.id
                )
              }
              M3Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                M3Text(subtask.title, fontSize: 14, fontWeight: .medium)
                M3Text("Owner: \(subtask.owner)", fontSize: 12, color: palette.onSurfaceVariant)
              }
              M3Badge(
                text: subtask.done ? "Done" : "Open",
                containerColor: subtask.done ? palette.primaryContainer : palette.surfaceContainerHigh,
                contentColor: subtask.done ? palette.onPrimaryContainer : palette.onSurfaceVariant
              )
            }
          }
        }
      }
      .key("flow-sub-list")

      M3Button("Approve & Notify Team", variant: .filled, modifier: .empty.fillMaxWidth()) {
        state.showSnackbar("Approved \(project.name) \(release.version) (\(pct)%)")
      }
      .key("flow-sub-cta")

      M3Spacer(height: 16).key("flow-sub-spacer")
    }
  }

  // MARK: - Flow 2: Validated Release Form

  @ComposeBuilder
  private func validatedReleaseFormPage(palette: MaterialColorPalette) -> any ComposeElement {
    let errorCount = state.formErrorCount
    let priorityLabel = SwiftComposeGalleryState.priorityOptions[state.formPriorityIndex]
    let dateLabel = SwiftComposeGalleryState.formatEpochDate(state.formDateEpochSeconds)

    M3LazyColumn(
      verticalSpacing: 8,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 4)
    ) {
      // Live Validation Status Banner
      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3Row(
          horizontalSpacing: 10,
          verticalAlignment: .centerVertically,
          modifier: .empty
            .fillMaxWidth()
            .background(errorCount > 0 ? palette.errorContainer : palette.primaryContainer)
            .padding(horizontal: 12, vertical: 8)
        ) {
          M3VectorIcon(
            svgPath: errorCount > 0 ? PhosphorIcons.warning : PhosphorIcons.checkCircle,
            size: 18,
            fillColor: errorCount > 0 ? palette.onErrorContainer : palette.onPrimaryContainer,
            fillCurrentContent: false,
            contentDescription: "Validation Status"
          )
          M3Text(
            errorCount > 0
              ? "\(errorCount) validation issue\(errorCount == 1 ? "" : "s") · Fix below or Auto-Fill"
              : "All release fields validated · Ready to schedule",
            fontSize: 13,
            fontWeight: .semiBold,
            color: errorCount > 0 ? palette.onErrorContainer : palette.onPrimaryContainer,
            modifier: .empty.weight(1.0)
          )
        }
      }
      .key("form-validation-banner")

      // Form Fields Card
      M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
        M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(12)) {
          M3OutlinedTextField(
            value: state.formProjectName,
            label: "Project Name",
            placeholder: "e.g. CrossSwift 2.4",
            supportingText: "Shown on release tag & changelog",
            errorText: state.formProjectNameError,
            isError: state.formProjectNameError != nil,
            singleLine: true,
            imeAction: .next,
            onSubmit: { _ in state.showSnackbar("Moved to Owner Email") },
            modifier: .empty.fillMaxWidth()
          ) { state.formProjectName = $0 }

          M3OutlinedTextField(
            value: state.formOwnerEmail,
            label: "Owner Email",
            placeholder: "release@crossswift.dev",
            supportingText: "Receives deployment alerts",
            errorText: state.formOwnerEmailError,
            isError: state.formOwnerEmailError != nil,
            singleLine: true,
            imeAction: .next,
            onSubmit: { _ in state.showSnackbar("Moved to Release Notes") },
            modifier: .empty.fillMaxWidth()
          ) { state.formOwnerEmail = $0 }

          M3OutlinedTextField(
            value: state.formReleaseNotes,
            label: "Release Notes",
            placeholder: "Summarize key highlights...",
            supportingText: "Published to release channel",
            errorText: state.formReleaseNotesError,
            isError: state.formReleaseNotesError != nil,
            singleLine: true,
            imeAction: .done,
            onSubmit: { _ in state.validateAndScheduleRelease() },
            modifier: .empty.fillMaxWidth()
          ) { state.formReleaseNotes = $0 }
        }
      }
      .key("form-fields-card")

      // Priority DropdownMenu + Release DatePicker + Compliance Switch
      M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(horizontal: 12, vertical: 10)) {
          M3Row(
            horizontalSpacing: 8,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            M3DropdownMenu(
              expanded: state.formPriorityMenuOpen,
              items: SwiftComposeGalleryState.priorityOptions,
              onSelect: { idx in
                state.formPriorityIndex = idx
                state.formPriorityMenuOpen = false
                state.showSnackbar("Priority set to \(SwiftComposeGalleryState.priorityOptions[idx])")
              },
              onDismiss: { state.formPriorityMenuOpen = false },
              modifier: .empty.weight(1.0)
            ) {
              M3Button("Priority: \(priorityLabel) ▾", variant: .outlined, modifier: .empty.fillMaxWidth()) {
                state.formPriorityMenuOpen = true
              }
            }
            M3Button(
              state.formDatePickerOpen ? "Hide Date" : "Date: \(dateLabel)",
              variant: .tonal,
              modifier: .empty.weight(1.0)
            ) {
              state.formDatePickerOpen.toggle()
            }
          }

          if state.formDatePickerOpen {
            M3DatePicker(
              epochSeconds: state.formDateEpochSeconds,
              modifier: .empty.fillMaxWidth()
            ) { newEpoch in
              state.formDateEpochSeconds = newEpoch
              state.showSnackbar("Target date updated to \(SwiftComposeGalleryState.formatEpochDate(newEpoch))")
            }
          }

          M3Row(
            horizontalSpacing: 8,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            M3Column(verticalSpacing: 1, modifier: .empty.weight(1.0)) {
              M3Text("QA & Security Sign-Off", fontSize: 13, fontWeight: .semiBold)
              M3Text(
                state.formComplianceSigned
                  ? "Compliance checklist confirmed"
                  : "Required before scheduling release",
                fontSize: 11,
                color: (!state.formComplianceSigned && state.formShowValidation)
                  ? palette.error
                  : palette.onSurfaceVariant
              )
            }
            M3Switch(checked: state.formComplianceSigned) {
              state.formComplianceSigned = $0
            }
          }
        }
      }
      .key("form-options-card")

      // Primary CTA + Helper Actions
      M3Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        M3Button("Validate & Schedule", variant: .filled, modifier: .empty.fillMaxWidth()) {
          state.validateAndScheduleRelease()
        }
        M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          M3Button("Auto-Fill Valid", variant: .tonal, modifier: .empty.weight(1.0)) {
            state.fillValidFormDemo()
          }
          M3Button("Show Errors", variant: .outlined, modifier: .empty.weight(1.0)) {
            state.triggerFormErrorsDemo()
          }
        }
      }
      .key("form-actions")

      M3Spacer(height: 14).key("form-bottom-spacer")
    }
  }

  // MARK: - Flow 3: Interactive Queue + PullToRefreshBox + SwipeToDismissBox + State Machine

  @ComposeBuilder
  private func interactiveQueuePage(palette: MaterialColorPalette) -> any ComposeElement {
    let items = state.visibleQueueItems
    let completedCount = items.filter { $0.completed }.count

    M3Column(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 6)
    ) {
      // State Machine Switcher (Loaded / Loading / Empty / Error)
      M3SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
        for viewState in QueueViewState.allCases {
          M3SegmentedButton(
            selected: state.queueViewState == viewState,
            label: viewState.label
          ) {
            state.queueViewState = viewState
            state.queueIsRefreshing = (viewState == .loading)
          }
        }
      }

      // Live Queue Telemetry & Gesture Hint Bar
      M3Row(
        horizontalSpacing: 8,
        verticalAlignment: .centerVertically,
        modifier: .empty
          .fillMaxWidth()
          .clipRounded(10)
          .background(palette.surfaceContainerHigh)
          .padding(horizontal: 12, vertical: 8)
      ) {
        M3VectorIcon(
          svgPath: PhosphorIcons.sync,
          size: 16,
          fillColor: palette.primary,
          fillCurrentContent: false,
          contentDescription: "Sync"
        )
        M3Text(
          "Pull to refresh · Swipe → Complete · ← Archive",
          fontSize: 12,
          color: palette.onSurfaceVariant,
          modifier: .empty.weight(1.0)
        )
        M3Badge(
          text: "\(completedCount)/\(items.count)",
          containerColor: palette.primaryContainer,
          contentColor: palette.onPrimaryContainer
        )
      }

      // Native PullToRefreshBox wrapping Queue Content
      M3PullToRefreshBox(
        isRefreshing: state.queueIsRefreshing,
        onRefresh: { state.refreshQueue() },
        modifier: .empty.fillMaxWidth().weight(1.0)
      ) {
        switch state.queueViewState {
        case .loaded:
          M3LazyColumn(
            verticalSpacing: 10,
            modifier: .empty.fillMaxSize()
          ) {
            for item in items {
              M3SwipeToDismissBox(
                enableStart: true,
                enableEnd: true,
                startLabel: item.completed ? "Reopen" : "Complete",
                endLabel: "Archive",
                startColor: palette.primaryContainer,
                endColor: palette.errorContainer,
                onDismissStart: { state.completeQueueItem(id: item.id) },
                onDismissEnd: { state.archiveQueueItem(id: item.id) },
                modifier: .empty.fillMaxWidth().clipRounded(12)
              ) {
                M3Card(
                  variant: item.completed ? .filled : .outlined,
                  onClick: { state.completeQueueItem(id: item.id) },
                  modifier: .empty.fillMaxWidth()
                ) {
                  M3ListItem(
                    headlineContent: {
                      M3Text(
                        item.title,
                        fontSize: 15,
                        fontWeight: .semiBold,
                        color: item.completed ? palette.onSurfaceVariant : palette.onSurface
                      )
                    },
                    supportingContent: {
                      M3Text(item.detail, fontSize: 12, color: palette.onSurfaceVariant)
                    },
                    leadingContent: {
                      M3VectorIcon(
                        svgPath: item.completed ? PhosphorIcons.checkCircle : PhosphorIcons.star,
                        size: 22,
                        fillColor: item.completed ? palette.primary : palette.secondary,
                        fillCurrentContent: false,
                        contentDescription: item.completed ? "Done" : "Pending"
                      )
                    },
                    trailingContent: {
                      M3Badge(
                        text: item.completed ? "Done" : item.tag,
                        containerColor: item.completed
                          ? palette.primaryContainer
                          : palette.secondaryContainer,
                        contentColor: item.completed
                          ? palette.onPrimaryContainer
                          : palette.onSecondaryContainer
                      )
                    }
                  )
                }
              }
              .key("queue-\(item.id)")
            }

            M3Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth().padding(vertical: 4)) {
              M3Button("Refresh Now (#\(state.queueRefreshCount))", variant: .tonal, modifier: .empty.weight(1.0)) {
                state.refreshQueue()
              }
              if items.count < 4 {
                M3Button("Restore All", variant: .outlined, modifier: .empty.weight(1.0)) {
                  state.restoreQueueItems()
                }
              }
            }
            .key("queue-footer-actions")

            M3Spacer(height: 16).key("queue-bottom-spacer")
          }

        case .loading:
          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(
              verticalSpacing: 14,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty.fillMaxWidth().padding(28)
            ) {
              M3CircularProgressIndicator(strokeWidth: 4.0)
              M3Text("Syncing Release Queue...", fontSize: 16, fontWeight: .semiBold)
              M3Text(
                "M3PullToRefreshBox isRefreshing = true · Streaming latest status",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              M3LinearProgressIndicator(modifier: .empty.fillMaxWidth())
              M3Button("Finish Sync", variant: .tonal) {
                state.refreshQueue()
              }
            }
          }

        case .empty:
          M3Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            M3Column(
              verticalSpacing: 12,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty.fillMaxWidth().padding(28)
            ) {
              tonalIconBadge(
                svgPath: PhosphorIcons.checkCircle,
                bg: palette.primaryContainer,
                fg: palette.onPrimaryContainer,
                size: 26
              )
              M3Text("Queue is Clear", fontSize: 17, fontWeight: .semiBold)
              M3Text(
                "All tasks were archived or completed. Pull down or tap below to reload.",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              M3Button("Restore Sample Queue", variant: .filled) {
                state.restoreQueueItems()
              }
            }
          }

        case .error:
          M3Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            M3Column(
              verticalSpacing: 12,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty
                .fillMaxWidth()
                .background(palette.errorContainer)
                .padding(24)
            ) {
              M3VectorIcon(
                svgPath: PhosphorIcons.danger,
                size: 30,
                fillColor: palette.onErrorContainer,
                fillCurrentContent: false,
                contentDescription: "Sync Error"
              )
              M3Text(
                "Unable to Reach Release Server",
                fontSize: 16,
                fontWeight: .semiBold,
                color: palette.onErrorContainer
              )
              M3Text(
                "Simulated network timeout state — retry to recover cleanly.",
                fontSize: 13,
                color: palette.onErrorContainer
              )
              M3Button("Retry Sync", variant: .filled) {
                state.refreshQueue()
              }
            }
          }
        }
      }
    }
  }
}
