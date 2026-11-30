import UIKit

// MARK: - Historique

final class HistoryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var entries: [HistoryEntry] = []

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.rowHeight = 64
        tableView.tableFooterView = UIView()
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)

        emptyLabel.text = "Aucune lecture pour l'instant."
        emptyLabel.textColor = Theme.secondaryText
        emptyLabel.textAlignment = .center
        emptyLabel.frame = view.bounds
        emptyLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(emptyLabel)

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Effacer", style: .plain, target: self, action: #selector(clearAll))
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Store.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        entries = Store.shared.history
        tableView.reloadData()
        emptyLabel.isHidden = !entries.isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = !entries.isEmpty
    }

    @objc private func clearAll() {
        let a = UIAlertController(title: "Effacer l'historique ?", message: nil, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Annuler", style: .cancel, handler: nil))
        a.addAction(UIAlertAction(title: "Effacer", style: .destructive) { _ in Store.shared.clearHistory() })
        present(a, animated: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return entries.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "h")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "h")
        let e = entries[indexPath.row]
        cell.backgroundColor = Theme.background
        let sel = UIView()
        sel.backgroundColor = Theme.surface2
        cell.selectedBackgroundView = sel
        cell.textLabel?.text = e.manga.title
        cell.textLabel?.textColor = Theme.text
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        cell.detailTextLabel?.text = "\(e.chapterLabel) · \(HistoryViewController.formatter.string(from: e.date))"
        cell.detailTextLabel?.textColor = Theme.secondaryText
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let e = entries[indexPath.row]
        if let ref = e.opds {
            guard let src = SourceStore.shared.find(ref.sourceId), let url = URL(string: ref.feedURL) else { return }
            navigationController?.pushViewController(
                OPDSFeedViewController(source: src, url: url, title: ref.feedTitle), animated: true)
            return
        }
        navigationController?.pushViewController(MangaDetailViewController(summary: e.manga), animated: true)
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete { Store.shared.removeHistory(at: indexPath.row) }
    }

    func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        return "Supprimer"
    }
}

// MARK: - Réglages

final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    private enum Row { case language, suggestive, readerMode, dataSaver, clearCache, about }
    private let sections: [(title: String, footer: String?, rows: [Row])] = [
        ("Source : MangaDex", "La langue détermine les mangas affichés dans Explorer et les chapitres proposés.", [.language, .suggestive]),
        ("Lecteur", "L'économie de données charge des images plus légères : plus rapide et moins gourmand en mémoire, recommandé sur les anciens iPad.", [.readerMode, .dataSaver]),
        ("Stockage", nil, [.clearCache]),
        ("À propos", "Les mangas proviennent de MangaDex (mangadex.org). Pensez à soutenir les auteurs et les équipes de traduction.", [.about])
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)
    }

    func numberOfSections(in tableView: UITableView) -> Int { return sections.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].title
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return sections[section].footer
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = Theme.surface
        cell.textLabel?.textColor = Theme.text
        cell.detailTextLabel?.textColor = Theme.secondaryText
        let sel = UIView()
        sel.backgroundColor = Theme.surface2
        cell.selectedBackgroundView = sel

        switch sections[indexPath.section].rows[indexPath.row] {
        case .language:
            cell.textLabel?.text = "Langue des chapitres"
            cell.detailTextLabel?.text = Settings.languageName(Settings.shared.language)
            cell.accessoryType = .disclosureIndicator
        case .suggestive:
            cell.textLabel?.text = "Afficher le contenu « suggestif »"
            cell.accessoryView = makeSwitch(Settings.shared.showSuggestive, #selector(suggestiveChanged(_:)))
            cell.selectionStyle = .none
        case .readerMode:
            cell.textLabel?.text = "Mode de lecture"
            cell.detailTextLabel?.text = Settings.shared.readerMode.title
            cell.accessoryType = .disclosureIndicator
        case .dataSaver:
            cell.textLabel?.text = "Économie de données"
            cell.accessoryView = makeSwitch(Settings.shared.dataSaver, #selector(dataSaverChanged(_:)))
            cell.selectionStyle = .none
        case .clearCache:
            cell.textLabel?.text = "Vider le cache des images"
            cell.textLabel?.textColor = Theme.accent
        case .about:
            let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            cell.textLabel?.text = "TachiPad"
            cell.detailTextLabel?.text = "Version \(v)"
            cell.selectionStyle = .none
        }
        return cell
    }

    private func makeSwitch(_ on: Bool, _ action: Selector) -> UISwitch {
        let s = UISwitch()
        s.isOn = on
        s.addTarget(self, action: action, for: .valueChanged)
        return s
    }

    @objc private func suggestiveChanged(_ s: UISwitch) { Settings.shared.showSuggestive = s.isOn }
    @objc private func dataSaverChanged(_ s: UISwitch) { Settings.shared.dataSaver = s.isOn }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let cell = tableView.cellForRow(at: indexPath) else { return }
        switch sections[indexPath.section].rows[indexPath.row] {
        case .language:
            let options: [(String, () -> Void)] = Settings.languages.map { lang in
                (lang.name, { [weak self] in
                    Settings.shared.language = lang.code
                    self?.tableView.reloadData()
                })
            }
            present(Theme.actionSheet(title: "Langue des chapitres", from: cell, options: options), animated: true)
        case .readerMode:
            let options: [(String, () -> Void)] = ReaderMode.all.map { m in
                (m.title, { [weak self] in
                    Settings.shared.readerMode = m
                    self?.tableView.reloadData()
                })
            }
            present(Theme.actionSheet(title: "Mode de lecture par défaut", from: cell, options: options), animated: true)
        case .clearCache:
            ImageLoader.shared.clearAll()
            let a = UIAlertController(title: "Cache vidé", message: nil, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
            present(a, animated: true)
        default:
            break
        }
    }
}
