import SwiftCompose

extension SwiftComposeGalleryRoot {
  // MARK: - Tab 2: Flows (Multi-Level Projects, Validated Form, Interactive Queue)

  @ComposeBuilder
  func flowsTabPage(palette: MaterialColorPalette) -> any ComposeElement {
    let isDrilledIntoProjects =
      state.flowsSubpage == .projects && state.selectedProjectID != nil

    Column(
      verticalSpacing: 0,
      modifier: .empty.fillMaxSize()
    ) {
      if !isDrilledIntoProjects {
        Box(
          modifier: .empty
            .fillMaxWidth()
            .padding(horizontal: 16, vertical: 8)
        ) {
          SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
            for subpage in FlowsSubpage.allCases {
              SegmentedButton(
                selected: state.flowsSubpage == subpage,
                label: subpage.label
              ) {
                state.flowsSubpage = subpage
              }
            }
          }
        }
      }

      Box(modifier: .empty.fillMaxWidth().weight(1.0)) {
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
    LazyColumn(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 8)
    ) {
      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        Row(
          horizontalSpacing: 12,
          verticalAlignment: .centerVertically,
          modifier: .empty.fillMaxWidth().padding(14)
        ) {
          tonalIconBadge(
            svgPath: PhosphorIcons.folder,
            bg: palette.primaryContainer,
            fg: palette.onPrimaryContainer
          )
          Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
            Text("3-Level Drill-Down Flow", fontSize: 15, fontWeight: .semiBold)
            Text(
              "Projects › Releases › Subtasks with native TopAppBar back navigation.",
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

        Card(
          variant: .outlined,
          onClick: {
            state.selectedProjectID = project.id
            state.selectedReleaseID = nil
          },
          modifier: .empty.fillMaxWidth()
        ) {
          Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
            Row(
              horizontalSpacing: 10,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                Text(project.name, fontSize: 16, fontWeight: .semiBold)
                Text(
                  "\(project.lead) · \(project.releases.count) release\(project.releases.count == 1 ? "" : "s")",
                  fontSize: 12,
                  color: palette.onSurfaceVariant
                )
              }
              Badge(
                text: project.badge,
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
              VectorIcon(
                svgPath: PhosphorIcons.chevronRight,
                size: 18,
                fillColor: palette.onSurfaceVariant,
                fillCurrentContent: false,
                contentDescription: "Open Project"
              )
            }
            LinearProgressIndicator(progress: progress, modifier: .empty.fillMaxWidth())
            Text(
              "\(doneTasks) of \(totalTasks) checklist items verified",
              fontSize: 12,
              color: palette.onSurfaceVariant
            )
          }
        }
        .key("flow-proj-\(project.id)")
      }

      Spacer(height: 16).key("flow-projects-spacer")
    }
  }

  @ComposeBuilder
  private func projectReleasesPage(
    project: GalleryProject,
    palette: MaterialColorPalette
  ) -> any ComposeElement {
    LazyColumn(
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
        Card(
          variant: .outlined,
          onClick: {
            state.selectedReleaseID = release.id
          },
          modifier: .empty.fillMaxWidth()
        ) {
          Column(verticalSpacing: 10, modifier: .empty.fillMaxWidth().padding(14)) {
            Row(
              horizontalSpacing: 10,
              verticalAlignment: .centerVertically,
              modifier: .empty.fillMaxWidth()
            ) {
              Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                Text("\(release.version) (\(release.channel))", fontSize: 16, fontWeight: .semiBold)
                Text(release.summary, fontSize: 12, color: palette.onSurfaceVariant)
              }
              Badge(
                text: "\(pct)%",
                containerColor: palette.primaryContainer,
                contentColor: palette.onPrimaryContainer
              )
              VectorIcon(
                svgPath: PhosphorIcons.chevronRight,
                size: 18,
                fillColor: palette.onSurfaceVariant,
                fillCurrentContent: false,
                contentDescription: "Open Subtasks"
              )
            }
            LinearProgressIndicator(
              progress: release.completionFraction,
              modifier: .empty.fillMaxWidth()
            )
          }
        }
        .key("flow-rel-\(release.id)")
      }

      Spacer(height: 16).key("flow-rel-spacer")
    }
  }

  @ComposeBuilder
  private func releaseSubtasksPage(
    project: GalleryProject,
    release: ProjectRelease,
    palette: MaterialColorPalette
  ) -> any ComposeElement {
    let pct = Int((release.completionFraction * 100.0).rounded())
    LazyColumn(
      verticalSpacing: 12,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 10)
    ) {
      statusPill(
        "Projects › \(project.name) › \(release.version)",
        bg: palette.secondaryContainer,
        fg: palette.onSecondaryContainer
      )
      .key("flow-sub-breadcrumb")

      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        Column(verticalSpacing: 8, modifier: .empty.fillMaxWidth().padding(14)) {
          Row(horizontalSpacing: 10, verticalAlignment: .centerVertically, modifier: .empty.fillMaxWidth()) {
            Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
              Text("Release Readiness", fontSize: 15, fontWeight: .semiBold)
              Text(release.summary, fontSize: 12, color: palette.onSurfaceVariant)
            }
            CircularProgressIndicator(progress: release.completionFraction, strokeWidth: 3.5)
          }
          LinearProgressIndicator(
            progress: release.completionFraction,
            modifier: .empty.fillMaxWidth()
          )
          Text("\(pct)% complete", fontSize: 12, fontWeight: .medium, color: palette.primary)
        }
      }
      .key("flow-sub-progress")

      sectionHeader("Subtasks", palette: palette).key("flow-sub-header")

      Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
        Column(verticalSpacing: 0, modifier: .empty.fillMaxWidth().padding(vertical: 4)) {
          for (idx, subtask) in release.subtasks.enumerated() {
            if idx > 0 {
              HorizontalDivider(color: palette.outlineVariant)
            }
            Row(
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
              Checkbox(checked: subtask.done) { _ in
                state.toggleSubtask(
                  projectID: project.id,
                  releaseID: release.id,
                  subtaskID: subtask.id
                )
              }
              Column(verticalSpacing: 2, modifier: .empty.weight(1.0)) {
                Text(subtask.title, fontSize: 14, fontWeight: .medium)
                Text("Owner: \(subtask.owner)", fontSize: 12, color: palette.onSurfaceVariant)
              }
              Badge(
                text: subtask.done ? "Done" : "Open",
                containerColor: subtask.done ? palette.primaryContainer : palette.surfaceContainerHigh,
                contentColor: subtask.done ? palette.onPrimaryContainer : palette.onSurfaceVariant
              )
            }
          }
        }
      }
      .key("flow-sub-list")

      Button("Approve & Notify Team", variant: .filled, modifier: .empty.fillMaxWidth()) {
        state.showSnackbar("Approved \(project.name) \(release.version) (\(pct)%)")
      }
      .key("flow-sub-cta")

      Spacer(height: 16).key("flow-sub-spacer")
    }
  }

  // MARK: - Flow 2: Validated Release Form

  @ComposeBuilder
  private func validatedReleaseFormPage(palette: MaterialColorPalette) -> any ComposeElement {
    let errorCount = state.formErrorCount
    let priorityLabel = SwiftComposeGalleryState.priorityOptions[state.formPriorityIndex]
    let dateLabel = SwiftComposeGalleryState.formatEpochDate(state.formDateEpochSeconds)

    LazyColumn(
      verticalSpacing: 8,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 4)
    ) {
      // Live Validation Status Banner
      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        Row(
          horizontalSpacing: 10,
          verticalAlignment: .centerVertically,
          modifier: .empty
            .fillMaxWidth()
            .background(errorCount > 0 ? palette.errorContainer : palette.primaryContainer)
            .padding(horizontal: 12, vertical: 8)
        ) {
          VectorIcon(
            svgPath: errorCount > 0 ? PhosphorIcons.warning : PhosphorIcons.checkCircle,
            size: 18,
            fillColor: errorCount > 0 ? palette.onErrorContainer : palette.onPrimaryContainer,
            fillCurrentContent: false,
            contentDescription: "Validation Status"
          )
          Text(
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
      Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
        Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(12)) {
          OutlinedTextField(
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

          OutlinedTextField(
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

          OutlinedTextField(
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
      Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
        Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth().padding(horizontal: 12, vertical: 10)) {
          Row(
            horizontalSpacing: 8,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            DropdownMenu(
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
              Button("Priority: \(priorityLabel) ▾", variant: .outlined, modifier: .empty.fillMaxWidth()) {
                state.formPriorityMenuOpen = true
              }
            }
            Button(
              state.formDatePickerOpen ? "Hide Date" : "Date: \(dateLabel)",
              variant: .tonal,
              modifier: .empty.weight(1.0)
            ) {
              state.formDatePickerOpen.toggle()
            }
          }

          if state.formDatePickerOpen {
            DatePicker(
              epochSeconds: state.formDateEpochSeconds,
              modifier: .empty.fillMaxWidth()
            ) { newEpoch in
              state.formDateEpochSeconds = newEpoch
              state.showSnackbar("Target date updated to \(SwiftComposeGalleryState.formatEpochDate(newEpoch))")
            }
          }

          Row(
            horizontalSpacing: 8,
            verticalAlignment: .centerVertically,
            modifier: .empty.fillMaxWidth()
          ) {
            Column(verticalSpacing: 1, modifier: .empty.weight(1.0)) {
              Text("QA & Security Sign-Off", fontSize: 13, fontWeight: .semiBold)
              Text(
                state.formComplianceSigned
                  ? "Compliance checklist confirmed"
                  : "Required before scheduling release",
                fontSize: 11,
                color: (!state.formComplianceSigned && state.formShowValidation)
                  ? palette.error
                  : palette.onSurfaceVariant
              )
            }
            Switch(checked: state.formComplianceSigned) {
              state.formComplianceSigned = $0
            }
          }
        }
      }
      .key("form-options-card")

      // Primary CTA + Helper Actions
      Column(verticalSpacing: 6, modifier: .empty.fillMaxWidth()) {
        Button("Validate & Schedule", variant: .filled, modifier: .empty.fillMaxWidth()) {
          state.validateAndScheduleRelease()
        }
        Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth()) {
          Button("Auto-Fill Valid", variant: .tonal, modifier: .empty.weight(1.0)) {
            state.fillValidFormDemo()
          }
          Button("Show Errors", variant: .outlined, modifier: .empty.weight(1.0)) {
            state.triggerFormErrorsDemo()
          }
        }
      }
      .key("form-actions")

      Spacer(height: 14).key("form-bottom-spacer")
    }
  }

  // MARK: - Flow 3: Interactive Queue + PullToRefreshBox + SwipeToDismissBox + State Machine

  @ComposeBuilder
  private func interactiveQueuePage(palette: MaterialColorPalette) -> any ComposeElement {
    let items = state.visibleQueueItems
    let completedCount = items.filter { $0.completed }.count

    Column(
      verticalSpacing: 10,
      modifier: .empty.fillMaxSize().padding(horizontal: 16, vertical: 6)
    ) {
      // State Machine Switcher (Loaded / Loading / Empty / Error)
      SingleChoiceSegmentedButtonRow(modifier: .empty.fillMaxWidth()) {
        for viewState in QueueViewState.allCases {
          SegmentedButton(
            selected: state.queueViewState == viewState,
            label: viewState.label
          ) {
            state.queueViewState = viewState
            state.queueIsRefreshing = (viewState == .loading)
          }
        }
      }

      // Live Queue Telemetry & Gesture Hint Bar
      Row(
        horizontalSpacing: 8,
        verticalAlignment: .centerVertically,
        modifier: .empty
          .fillMaxWidth()
          .clipRounded(10)
          .background(palette.surfaceContainerHigh)
          .padding(horizontal: 12, vertical: 8)
      ) {
        VectorIcon(
          svgPath: PhosphorIcons.sync,
          size: 16,
          fillColor: palette.primary,
          fillCurrentContent: false,
          contentDescription: "Sync"
        )
        Text(
          "Pull to refresh · Swipe → Complete · ← Archive",
          fontSize: 12,
          color: palette.onSurfaceVariant,
          modifier: .empty.weight(1.0)
        )
        Badge(
          text: "\(completedCount)/\(items.count)",
          containerColor: palette.primaryContainer,
          contentColor: palette.onPrimaryContainer
        )
      }

      // Native PullToRefreshBox wrapping Queue Content
      PullToRefreshBox(
        isRefreshing: state.queueIsRefreshing,
        onRefresh: { state.refreshQueue() },
        modifier: .empty.fillMaxWidth().weight(1.0)
      ) {
        switch state.queueViewState {
        case .loaded:
          LazyColumn(
            verticalSpacing: 10,
            modifier: .empty.fillMaxSize()
          ) {
            for item in items {
              SwipeToDismissBox(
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
                Card(
                  variant: item.completed ? .filled : .outlined,
                  onClick: { state.completeQueueItem(id: item.id) },
                  modifier: .empty.fillMaxWidth()
                ) {
                  ListItem(
                    headlineContent: {
                      Text(
                        item.title,
                        fontSize: 15,
                        fontWeight: .semiBold,
                        color: item.completed ? palette.onSurfaceVariant : palette.onSurface
                      )
                    },
                    supportingContent: {
                      Text(item.detail, fontSize: 12, color: palette.onSurfaceVariant)
                    },
                    leadingContent: {
                      VectorIcon(
                        svgPath: item.completed ? PhosphorIcons.checkCircle : PhosphorIcons.star,
                        size: 22,
                        fillColor: item.completed ? palette.primary : palette.secondary,
                        fillCurrentContent: false,
                        contentDescription: item.completed ? "Done" : "Pending"
                      )
                    },
                    trailingContent: {
                      Badge(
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

            Row(horizontalSpacing: 8, modifier: .empty.fillMaxWidth().padding(vertical: 4)) {
              Button("Refresh Now (#\(state.queueRefreshCount))", variant: .tonal, modifier: .empty.weight(1.0)) {
                state.refreshQueue()
              }
              if items.count < 4 {
                Button("Restore All", variant: .outlined, modifier: .empty.weight(1.0)) {
                  state.restoreQueueItems()
                }
              }
            }
            .key("queue-footer-actions")

            Spacer(height: 16).key("queue-bottom-spacer")
          }

        case .loading:
          Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            Column(
              verticalSpacing: 14,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty.fillMaxWidth().padding(28)
            ) {
              CircularProgressIndicator(strokeWidth: 4.0)
              Text("Syncing Release Queue...", fontSize: 16, fontWeight: .semiBold)
              Text(
                "PullToRefreshBox isRefreshing = true · Streaming latest status",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              LinearProgressIndicator(modifier: .empty.fillMaxWidth())
              Button("Finish Sync", variant: .tonal) {
                state.refreshQueue()
              }
            }
          }

        case .empty:
          Card(variant: .outlined, modifier: .empty.fillMaxWidth()) {
            Column(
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
              Text("Queue is Clear", fontSize: 17, fontWeight: .semiBold)
              Text(
                "All tasks were archived or completed. Pull down or tap below to reload.",
                fontSize: 13,
                color: palette.onSurfaceVariant
              )
              Button("Restore Sample Queue", variant: .filled) {
                state.restoreQueueItems()
              }
            }
          }

        case .error:
          Card(variant: .filled, modifier: .empty.fillMaxWidth()) {
            Column(
              verticalSpacing: 12,
              horizontalAlignment: .centerHorizontally,
              modifier: .empty
                .fillMaxWidth()
                .background(palette.errorContainer)
                .padding(24)
            ) {
              VectorIcon(
                svgPath: PhosphorIcons.danger,
                size: 30,
                fillColor: palette.onErrorContainer,
                fillCurrentContent: false,
                contentDescription: "Sync Error"
              )
              Text(
                "Unable to Reach Release Server",
                fontSize: 16,
                fontWeight: .semiBold,
                color: palette.onErrorContainer
              )
              Text(
                "Simulated network timeout state — retry to recover cleanly.",
                fontSize: 13,
                color: palette.onErrorContainer
              )
              Button("Retry Sync", variant: .filled) {
                state.refreshQueue()
              }
            }
          }
        }
      }
    }
  }
}
