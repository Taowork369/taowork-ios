// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Search Source Picker Sheet (Fixed Groups + One-Time Single/Multi-Site Selection)

import MarcoIOSCore
import UIKit

// MARK: - Group Editor Controller (Create / Edit Fixed Search Source Group)

private final class SearchSourceGroupEditorViewController: UIViewController,
    UITableViewDataSource,
    UITableViewDelegate,
    UITextFieldDelegate,
    UISearchBarDelegate
{
    private let sites: [CmsSite]
    private let existingGroup: SearchSourceGroup?
    private var selectedKeys: Set<String>
    private var filterText: String = ""
    private let onSave: (SearchSourceGroup) -> Void

    private let nameField = UITextField()
    private let searchBar = UISearchBar()
    private let statusLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    init(
        sites: [CmsSite],
        existingGroup: SearchSourceGroup? = nil,
        initialSelectedKeys: Set<String> = [],
        onSave: @escaping (SearchSourceGroup) -> Void
    ) {
        self.sites = sites
        self.existingGroup = existingGroup
        if let existing = existingGroup {
            self.selectedKeys = Set(existing.siteKeys)
        } else {
            self.selectedKeys = initialSelectedKeys
        }
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var filteredSites: [CmsSite] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sites }
        return sites.filter {
            $0.name.lowercased().contains(q)
                || $0.group.lowercased().contains(q)
                || $0.key.lowercased().contains(q)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = existingGroup == nil ? "新建固定搜索分组" : "编辑搜索分组"
        view.backgroundColor = MarcoColors.canvasBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(handleCancel)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "保存",
            style: .done,
            target: self,
            action: #selector(handleSave)
        )

        let header = UIStackView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.axis = .vertical
        header.spacing = 8
        view.addSubview(header)

        let nameCard = UIView()
        nameCard.backgroundColor = MarcoColors.cardSurface
        nameCard.applyContinuousCorners(12)
        nameCard.applyHairlineBorder()

        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.placeholder = "输入分组名称（如：4K 网盘、追剧常用）"
        nameField.text = existingGroup?.name
        nameField.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        nameField.textColor = MarcoColors.primaryText
        nameField.clearButtonMode = .whileEditing
        nameField.returnKeyType = .done
        nameField.delegate = self
        nameCard.addSubview(nameField)
        NSLayoutConstraint.activate([
            nameField.topAnchor.constraint(equalTo: nameCard.topAnchor, constant: 10),
            nameField.bottomAnchor.constraint(equalTo: nameCard.bottomAnchor, constant: -10),
            nameField.leadingAnchor.constraint(equalTo: nameCard.leadingAnchor, constant: 12),
            nameField.trailingAnchor.constraint(equalTo: nameCard.trailingAnchor, constant: -12),
        ])

        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "筛选片源名称…"
        searchBar.delegate = self

        let quickRow = UIStackView()
        quickRow.axis = .horizontal
        quickRow.spacing = 8
        quickRow.alignment = .center

        statusLabel.font = MarcoTypography.caption
        statusLabel.textColor = MarcoColors.secondaryText

        let selectAllBtn = UIButton(type: .system)
        selectAllBtn.setTitle("全选当前", for: .normal)
        selectAllBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
        selectAllBtn.addTarget(self, action: #selector(handleSelectAllFiltered), for: .touchUpInside)

        let clearBtn = UIButton(type: .system)
        clearBtn.setTitle("清空", for: .normal)
        clearBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        clearBtn.setTitleColor(MarcoColors.destructive, for: .normal)
        clearBtn.addTarget(self, action: #selector(handleClearSelection), for: .touchUpInside)

        quickRow.addArrangedSubview(statusLabel)
        quickRow.addArrangedSubview(UIView())
        quickRow.addArrangedSubview(selectAllBtn)
        quickRow.addArrangedSubview(clearBtn)

        header.addArrangedSubview(nameCard)
        header.addArrangedSubview(searchBar)
        header.addArrangedSubview(quickRow)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: guide.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        refreshStatus()
    }

    private func refreshStatus() {
        let validSelected = selectedKeys.intersection(Set(sites.map(\.key)))
        statusLabel.text = "已勾选 \(validSelected.count) / \(sites.count) 个固定片源"
        navigationItem.rightBarButtonItem?.isEnabled = !validSelected.isEmpty
    }

    private func closeEditor() {
        if let nav = navigationController, nav.viewControllers.first !== self {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func handleCancel() {
        closeEditor()
    }

    @objc private func handleSelectAllFiltered() {
        MarcoHaptics.light()
        for site in filteredSites {
            selectedKeys.insert(site.key)
        }
        refreshStatus()
        tableView.reloadData()
    }

    @objc private func handleClearSelection() {
        MarcoHaptics.light()
        selectedKeys.removeAll()
        refreshStatus()
        tableView.reloadData()
    }

    @objc private func handleSave() {
        let validOrder = sites.map(\.key).filter { selectedKeys.contains($0) }
        guard !validOrder.isEmpty else {
            let alert = UIAlertController(title: "请至少选择一个片源", message: "固定分组中需要包含至少一个参与搜索的片源。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好的", style: .default))
            present(alert, animated: true)
            return
        }
        let rawName = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedName: String = {
            if !rawName.isEmpty { return rawName }
            if validOrder.count == 1, let only = sites.first(where: { $0.key == validOrder[0] }) {
                return only.name
            }
            return "常用分组（\(validOrder.count)源）"
        }()
        let group = SearchSourceGroup(
            id: existingGroup?.id ?? UUID().uuidString,
            name: resolvedName,
            siteKeys: validOrder,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        MarcoHaptics.success()
        onSave(group)
        closeEditor()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        filterText = searchText
        tableView.reloadData()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredSites.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "editor_site")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "editor_site")
        let site = filteredSites[indexPath.row]
        cell.backgroundColor = MarcoColors.cardSurface
        cell.textLabel?.text = site.name
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.detailTextLabel?.text = site.group.isEmpty ? site.key : site.group
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        cell.accessoryType = selectedKeys.contains(site.key) ? .checkmark : .none
        cell.tintColor = MarcoColors.accentTint
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let key = filteredSites[indexPath.row].key
        if selectedKeys.contains(key) {
            selectedKeys.remove(key)
        } else {
            selectedKeys.insert(key)
        }
        MarcoHaptics.light()
        refreshStatus()
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}

// MARK: - Unified Search Source Scope Picker Sheet (One-Time Single/Multi + Fixed Groups)

public final class SearchSourcePickerSheetViewController: UIViewController,
    UITableViewDataSource,
    UITableViewDelegate,
    UISearchBarDelegate
{
    public enum InitialTab: Int {
        case oneTimeSelection = 0
        case fixedGroups = 1
    }

    private let store: AppStateStore
    private let sites: [CmsSite]
    private var activeTab: InitialTab
    private var currentMode: SearchSourceSelectionMode
    private var adHocSelectedKeys: Set<String>
    private var filterText: String = ""

    private let onApplyScope: (SearchSourceSelectionMode) -> Void
    private let onGroupsChanged: (() -> Void)?

    private let segmentControl = UISegmentedControl(items: ["单次选源", "固定分组"])
    private let searchBar = UISearchBar()
    private let actionRow = UIStackView()
    private let statusLabel = UILabel()
    private let selectAllBtn = UIButton(type: .system)
    private let saveAsGroupBtn = UIButton(type: .system)
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    public init(
        store: AppStateStore = .shared,
        sites: [CmsSite],
        currentMode: SearchSourceSelectionMode,
        initialTab: InitialTab = .oneTimeSelection,
        onApplyScope: @escaping (SearchSourceSelectionMode) -> Void,
        onGroupsChanged: (() -> Void)? = nil
    ) {
        self.store = store
        self.sites = sites
        self.activeTab = initialTab
        self.currentMode = currentMode
        self.onApplyScope = onApplyScope
        self.onGroupsChanged = onGroupsChanged

        let groups = store.storage.searchSourceGroups(isPrivateSpace: store.isPrivacySpaceUnlocked)
        switch currentMode {
        case .adHoc(let keys):
            self.adHocSelectedKeys = Set(keys).intersection(Set(sites.map(\.key)))
        case .fixedGroup(let gid):
            if let grp = groups.first(where: { $0.id == gid }) {
                self.adHocSelectedKeys = Set(grp.siteKeys).intersection(Set(sites.map(\.key)))
            } else {
                self.adHocSelectedKeys = []
            }
        case .all:
            self.adHocSelectedKeys = []
        }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var isPrivate: Bool { store.isPrivacySpaceUnlocked }

    private var savedGroups: [SearchSourceGroup] {
        store.storage.searchSourceGroups(isPrivateSpace: isPrivate)
    }

    private var filteredSites: [CmsSite] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sites }
        return sites.filter {
            $0.name.lowercased().contains(q)
                || $0.group.lowercased().contains(q)
                || $0.key.lowercased().contains(q)
        }
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "选择搜索片源"
        view.backgroundColor = MarcoColors.canvasBackground
        accessibilityIdentifierForTesting()

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "应用",
            style: .done,
            target: self,
            action: #selector(handleApplyRightButton)
        )

        let topStack = UIStackView()
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topStack.axis = .vertical
        topStack.spacing = 8
        view.addSubview(topStack)

        segmentControl.selectedSegmentIndex = activeTab.rawValue
        segmentControl.addTarget(self, action: #selector(handleSegmentChanged), for: .valueChanged)
        topStack.addArrangedSubview(segmentControl)

        searchBar.searchBarStyle = .minimal
        searchBar.placeholder = "筛选片源名称（点击行多选，点右侧「单搜」立即单选）"
        searchBar.delegate = self
        topStack.addArrangedSubview(searchBar)

        actionRow.axis = .horizontal
        actionRow.spacing = 10
        actionRow.alignment = .center

        statusLabel.font = MarcoTypography.caption
        statusLabel.textColor = MarcoColors.secondaryText
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        selectAllBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
        selectAllBtn.addTarget(self, action: #selector(handleToggleSelectAll), for: .touchUpInside)

        saveAsGroupBtn.setTitle("存为分组", for: .normal)
        saveAsGroupBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
        saveAsGroupBtn.setTitleColor(MarcoColors.accentTint, for: .normal)
        saveAsGroupBtn.addTarget(self, action: #selector(handleSaveCurrentAsGroup), for: .touchUpInside)

        actionRow.addArrangedSubview(statusLabel)
        actionRow.addArrangedSubview(UIView())
        actionRow.addArrangedSubview(saveAsGroupBtn)
        actionRow.addArrangedSubview(selectAllBtn)
        topStack.addArrangedSubview(actionRow)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 10),
            topStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            topStack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        refreshHeaderForCurrentTab()
    }

    private func accessibilityIdentifierForTesting() {
        view.accessibilityIdentifier = "marco.search.source_picker_sheet"
    }

    private func refreshHeaderForCurrentTab() {
        let isOneTime = (activeTab == .oneTimeSelection)
        searchBar.isHidden = !isOneTime
        actionRow.isHidden = !isOneTime
        if isOneTime {
            let validCount = adHocSelectedKeys.intersection(Set(sites.map(\.key))).count
            if validCount == 0 {
                statusLabel.text = "勾选片源单次多选，或点「单搜」快速单选"
                navigationItem.rightBarButtonItem?.title = "搜全部"
            } else if validCount == 1 {
                statusLabel.text = "本次单选 1 个片源"
                navigationItem.rightBarButtonItem?.title = "开始单搜"
            } else {
                statusLabel.text = "本次多选 \(validCount) / \(sites.count) 个片源"
                navigationItem.rightBarButtonItem?.title = "应用 (\(validCount))"
            }
            let allVisibleSelected = !filteredSites.isEmpty && filteredSites.allSatisfy { adHocSelectedKeys.contains($0.key) }
            selectAllBtn.setTitle(allVisibleSelected ? "清空" : "全选", for: .normal)
            saveAsGroupBtn.isEnabled = validCount > 0
            saveAsGroupBtn.alpha = validCount > 0 ? 1.0 : 0.42
            navigationItem.rightBarButtonItem?.isEnabled = true
        } else {
            navigationItem.rightBarButtonItem?.title = "新建分组"
            navigationItem.rightBarButtonItem?.isEnabled = !sites.isEmpty
        }
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    @objc private func handleSegmentChanged() {
        MarcoHaptics.selection()
        activeTab = InitialTab(rawValue: segmentControl.selectedSegmentIndex) ?? .oneTimeSelection
        refreshHeaderForCurrentTab()
        tableView.reloadData()
    }

    @objc private func handleToggleSelectAll() {
        MarcoHaptics.light()
        let visible = filteredSites
        let allSelected = !visible.isEmpty && visible.allSatisfy { adHocSelectedKeys.contains($0.key) }
        if allSelected {
            for s in visible { adHocSelectedKeys.remove(s.key) }
        } else {
            for s in visible { adHocSelectedKeys.insert(s.key) }
        }
        refreshHeaderForCurrentTab()
        tableView.reloadData()
    }

    @objc private func handleSaveCurrentAsGroup() {
        let validKeys = adHocSelectedKeys.intersection(Set(sites.map(\.key)))
        guard !validKeys.isEmpty else { return }
        presentGroupEditor(existing: nil, preselectedKeys: validKeys)
    }

    @objc private func handleApplyRightButton() {
        if activeTab == .fixedGroups {
            presentGroupEditor(existing: nil, preselectedKeys: adHocSelectedKeys)
            return
        }
        let orderedKeys = sites.map(\.key).filter { adHocSelectedKeys.contains($0) }
        let mode: SearchSourceSelectionMode = orderedKeys.isEmpty || orderedKeys.count == sites.count
            ? .all
            : .adHoc(siteKeys: orderedKeys)
        MarcoHaptics.selection()
        onApplyScope(mode)
        dismiss(animated: true)
    }

    private func presentGroupEditor(existing: SearchSourceGroup?, preselectedKeys: Set<String>) {
        let editor = SearchSourceGroupEditorViewController(
            sites: sites,
            existingGroup: existing,
            initialSelectedKeys: preselectedKeys
        ) { [weak self] saved in
            guard let self = self else { return }
            self.store.storage.upsertSearchSourceGroup(saved, activate: true, isPrivateSpace: self.isPrivate)
            self.currentMode = .fixedGroup(groupId: saved.id)
            self.activeTab = .fixedGroups
            self.segmentControl.selectedSegmentIndex = InitialTab.fixedGroups.rawValue
            self.onGroupsChanged?()
            self.onApplyScope(.fixedGroup(groupId: saved.id))
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            self.refreshHeaderForCurrentTab()
            self.tableView.reloadData()
        }
        MarcoModalPresenter.expandSheetToLarge(for: self)
        if let nav = navigationController {
            nav.pushViewController(editor, animated: true)
        } else {
            let nav = UINavigationController(rootViewController: editor)
            nav.modalPresentationStyle = .formSheet
            present(nav, animated: true)
        }
    }

    // MARK: - UISearchBarDelegate

    public func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        filterText = searchText
        refreshHeaderForCurrentTab()
        tableView.reloadData()
    }

    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    // MARK: - UITableViewDataSource & Delegate

    public func numberOfSections(in tableView: UITableView) -> Int {
        activeTab == .oneTimeSelection ? 1 : 2
    }

    public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if activeTab == .oneTimeSelection {
            return "本次单次选源（不影响已保存的固定分组）"
        }
        return section == 0 ? "默认范围" : "已保存固定分组（左滑可删除，点编辑可修改）"
    }

    public func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if activeTab == .oneTimeSelection {
            return "点击片源行可勾选多源并发搜索；点击右侧「单搜」立即只搜这一个片源。"
        }
        if section == 1 && savedGroups.isEmpty {
            return "暂无固定分组，点击右上角「新建分组」可将常用 4K / 网盘 / 采集源固定为分组一键切换。"
        }
        return nil
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if activeTab == .oneTimeSelection {
            return filteredSites.count
        }
        if section == 0 { return 1 }
        return savedGroups.count + 1
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if activeTab == .oneTimeSelection {
            let cell = tableView.dequeueReusableCell(withIdentifier: "one_time_site")
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: "one_time_site")
            let site = filteredSites[indexPath.row]
            let isChecked = adHocSelectedKeys.contains(site.key)
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = site.name
            cell.textLabel?.textColor = MarcoColors.primaryText
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: isChecked ? .semibold : .regular)
            cell.detailTextLabel?.text = site.group.isEmpty ? site.key : site.group
            cell.detailTextLabel?.textColor = MarcoColors.secondaryText
            cell.imageView?.image = MarcoSymbols.image(
                isChecked ? "checkmark.circle.fill" : "circle",
                pointSize: 19,
                weight: .semibold,
                hierarchicalColor: isChecked ? MarcoColors.accentTint : MarcoColors.tertiaryText
            )

            let singleBtn = UIButton(type: .system)
            singleBtn.setTitle("单搜", for: .normal)
            singleBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
            singleBtn.setTitleColor(MarcoColors.accentTint, for: .normal)
            singleBtn.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
            singleBtn.applyContinuousCorners(12)
            singleBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            singleBtn.sizeToFit()
            singleBtn.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                MarcoHaptics.selection()
                self.onApplyScope(.adHoc(siteKeys: [site.key]))
                self.dismiss(animated: true)
            }, for: .touchUpInside)
            cell.accessoryView = singleBtn
            return cell
        }

        if indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "group_all")
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: "group_all")
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = "全部可用片源"
            cell.textLabel?.textColor = MarcoColors.primaryText
            cell.detailTextLabel?.text = "共 \(sites.count) 个可搜索片源"
            cell.detailTextLabel?.textColor = MarcoColors.secondaryText
            cell.accessoryView = nil
            cell.accessoryType = (currentMode == .all) ? .checkmark : .none
            cell.tintColor = MarcoColors.accentTint
            return cell
        }

        let groups = savedGroups
        if indexPath.row == groups.count {
            let cell = tableView.dequeueReusableCell(withIdentifier: "group_add")
                ?? UITableViewCell(style: .default, reuseIdentifier: "group_add")
            cell.backgroundColor = MarcoColors.cardSurface
            cell.textLabel?.text = "+ 新建固定搜索分组"
            cell.textLabel?.textColor = MarcoColors.accentTint
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            cell.accessoryView = nil
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        let group = groups[indexPath.row]
        let siteByKey = Dictionary(sites.map { ($0.key, $0.name) }, uniquingKeysWith: { first, _ in first })
        let matchedNames = group.siteKeys.compactMap { siteByKey[$0] }
        let preview = matchedNames.isEmpty
            ? "当前无匹配片源（可能所属订阅已关闭）"
            : "\(matchedNames.count) 个源 · \(matchedNames.prefix(4).joined(separator: "、"))"

        let cell = tableView.dequeueReusableCell(withIdentifier: "group_row")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "group_row")
        cell.backgroundColor = MarcoColors.cardSurface
        cell.textLabel?.text = group.name
        cell.textLabel?.textColor = MarcoColors.primaryText
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        cell.detailTextLabel?.text = preview
        cell.detailTextLabel?.textColor = MarcoColors.secondaryText
        cell.accessoryView = nil
        cell.accessoryType = (currentMode == .fixedGroup(groupId: group.id)) ? .checkmark : .none
        cell.tintColor = MarcoColors.accentTint
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if activeTab == .oneTimeSelection {
            let key = filteredSites[indexPath.row].key
            if adHocSelectedKeys.contains(key) {
                adHocSelectedKeys.remove(key)
            } else {
                adHocSelectedKeys.insert(key)
            }
            MarcoHaptics.light()
            refreshHeaderForCurrentTab()
            tableView.reloadRows(at: [indexPath], with: .none)
            return
        }

        if indexPath.section == 0 {
            MarcoHaptics.selection()
            store.storage.setActiveSearchSourceGroupId(nil, isPrivateSpace: isPrivate)
            currentMode = .all
            onGroupsChanged?()
            onApplyScope(.all)
            dismiss(animated: true)
            return
        }

        let groups = savedGroups
        if indexPath.row == groups.count {
            presentGroupEditor(existing: nil, preselectedKeys: adHocSelectedKeys)
            return
        }

        let group = groups[indexPath.row]
        MarcoHaptics.selection()
        store.storage.setActiveSearchSourceGroupId(group.id, isPrivateSpace: isPrivate)
        currentMode = .fixedGroup(groupId: group.id)
        onGroupsChanged?()
        onApplyScope(.fixedGroup(groupId: group.id))
        dismiss(animated: true)
    }

    public func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard activeTab == .fixedGroups, indexPath.section == 1 else { return nil }
        let groups = savedGroups
        guard groups.indices.contains(indexPath.row) else { return nil }
        let group = groups[indexPath.row]

        let deleteAction = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            self.store.storage.deleteSearchSourceGroup(id: group.id, isPrivateSpace: self.isPrivate)
            if self.currentMode == .fixedGroup(groupId: group.id) {
                self.currentMode = .all
                self.onApplyScope(.all)
            }
            self.onGroupsChanged?()
            NotificationCenter.default.post(name: .marcoStateDidChange, object: self.store)
            tableView.reloadData()
            done(true)
        }
        let editAction = UIContextualAction(style: .normal, title: "编辑") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            self.presentGroupEditor(existing: group, preselectedKeys: Set(group.siteKeys))
            done(true)
        }
        editAction.backgroundColor = MarcoColors.accentTint
        return UISwipeActionsConfiguration(actions: [deleteAction, editAction])
    }
}
