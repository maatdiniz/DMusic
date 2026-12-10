import SwiftUI

/// Pedido para ajustar os gêneros de uma música ou de um álbum inteiro.
struct GenrePickerRequest: Identifiable {
    let id = UUID()
    let title: String
    let songs: [Song]
    /// Preenchido quando o ajuste vale para o álbum todo.
    let albumId: String?
}

extension GenreTaxonomy {
    /// Nomes das famílias de uma música (ou da maioria das faixas de um grupo), em ordem de contagem.
    static func familyLabels(for songs: [Song], limit: Int = 3) -> [String] {
        var counts: [GenreFamily: Int] = [:]
        for s in songs { for f in Set(tags(for: s).map(\.family)) { counts[f, default: 0] += 1 } }
        let threshold = max(1, (songs.count + 1) / 2)
        return counts.filter { $0.value >= threshold && $0.key != .other }
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { $0.key.rawValue }
    }
}

/// Escolha manual das famílias e dos subgêneros. Alimenta os modos de gênero e o pool do Automix.
struct GenrePickerSheet: View {
    let request: GenrePickerRequest
    @Environment(AuthViewModel.self) private var auth
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var revision = 0
    /// Todas as tags de gênero da biblioteca (Navidrome), da mais usada para a menos usada.
    @State private var libraryGenres: [GenreInfo] = []
    @State private var subQuery = ""

    private var detectedText: String {
        var seen: [String] = []
        for s in request.songs {
            for raw in ([s.genre] + (s.genres ?? []).map { Optional($0.name) }).compactMap({ $0 }) where !raw.isEmpty && !seen.contains(raw) {
                seen.append(raw)
            }
        }
        return seen.isEmpty ? "Nenhum gênero na tag do arquivo" : seen.prefix(4).joined(separator: " • ")
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    /// Tag de gênero no arquivo de todas as faixas do pedido (não dá para tirar por aqui).
    private func inFile(_ tag: String) -> Bool {
        request.songs.allSatisfy { s in GenreTaxonomy.fileTags(for: s).contains { Self.same($0, tag) } }
    }

    /// Tag extra (escolhida no app) em todas as faixas do pedido.
    private func hasExtra(_ tag: String) -> Bool {
        _ = revision
        return request.songs.allSatisfy { s in
            GenreAssignments.shared.extraTags(songId: s.id, albumId: s.albumId).contains { Self.same($0, tag) }
        }
    }

    /// Subgêneros listados: os já escolhidos primeiro, depois os da biblioteca (filtrados pela busca).
    private var subgenreRows: [String] {
        _ = revision
        var chosen: [String] = []
        for s in request.songs {
            for t in GenreAssignments.shared.extraTags(songId: s.id, albumId: s.albumId) where !chosen.contains(where: { Self.same($0, t) }) {
                chosen.append(t)
            }
        }
        let q = subQuery.trimmingCharacters(in: .whitespaces)
        let library = libraryGenres.map(\.value).filter { name in
            !name.isEmpty && !chosen.contains { Self.same($0, name) }
                && (q.isEmpty || name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }
        let chosenShown = chosen.filter { q.isEmpty || $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return chosenShown + library
    }

    /// Família(s) em que a tag cai, para mostrar embaixo do nome.
    private func familyCaption(_ tag: String) -> String {
        let fams = Set(GenreTaxonomy.tags(forTag: tag).map(\.family))
        return GenreFamily.allCases.filter { fams.contains($0) }.map(\.rawValue).joined(separator: " • ")
    }

    /// Ligada quando todas as faixas do pedido estão na família.
    private func isOn(_ fam: GenreFamily) -> Bool {
        _ = revision
        return request.songs.allSatisfy { GenreTaxonomy.tags(for: $0).contains { $0.family == fam } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(detectedText).font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text(request.albumId != nil ? "Tags do álbum" : "Tag do arquivo")
                }
                .themedListRow(theme)
                Section {
                    ForEach(GenreFamily.allCases.filter { $0 != .other }) { fam in
                        Button {
                            GenreAssignments.shared.set(fam, enabled: !isOn(fam), songs: request.songs, albumId: request.albumId)
                            revision += 1
                        } label: {
                            HStack(spacing: 12) {
                                DMusicMark(color: fam.tint).frame(width: 24, height: 24)
                                Text(fam.rawValue).foregroundStyle(.primary)
                                Spacer()
                                if isOn(fam) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(fam.tint)
                                } else {
                                    Image(systemName: "circle").foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                } header: {
                    Text(request.albumId != nil ? "Incluir o álbum em" : "Incluir a música em")
                } footer: {
                    Text("Uma faixa pode estar em várias famílias. O Automix e os mixes por gênero usam essas escolhas para montar a fila.")
                }
                .themedListRow(theme)
                Section {
                    TextField("Buscar ou criar subgênero", text: $subQuery)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    let query = subQuery.trimmingCharacters(in: .whitespaces)
                    let rows = subgenreRows
                    if !query.isEmpty && !rows.contains(where: { Self.same($0, query) }) {
                        Button {
                            GenreAssignments.shared.setExtra(query, enabled: true, songs: request.songs, albumId: request.albumId)
                            subQuery = ""
                            revision += 1
                        } label: {
                            Label("Adicionar “\(query)”", systemImage: "plus.circle.fill")
                        }
                    }
                    ForEach(rows, id: \.self) { tag in
                        subgenreRow(tag)
                    }
                    if rows.isEmpty && query.isEmpty {
                        Text(libraryGenres.isEmpty ? "Carregando gêneros da biblioteca…" : "Nenhum gênero na biblioteca")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Subgêneros")
                } footer: {
                    Text("Gêneros que já existem na biblioteca. Valem no app como se estivessem na tag do arquivo (o arquivo no servidor não muda) e levam a faixa para a família do subgênero.")
                }
                .themedListRow(theme)
                Section {
                    Button("Restaurar automático", systemImage: "arrow.uturn.backward") {
                        GenreAssignments.shared.reset(songs: request.songs, albumId: request.albumId)
                        revision += 1
                    }
                }
                .themedListRow(theme)
            }
            .themedListSurface(theme)
            .flatSheetBar(request.title, trailing: ("OK", { dismiss() }))
            .task {
                guard let client = auth.client, let genres = try? await client.genres() else { return }
                libraryGenres = genres.sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
            }
        }
        .themedSheetBackground(theme)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func subgenreRow(_ tag: String) -> some View {
        let fromFile = inFile(tag)
        let on = fromFile || hasExtra(tag)
        let count = libraryGenres.first { Self.same($0.value, tag) }?.songCount
        Button {
            GenreAssignments.shared.setExtra(tag, enabled: !on, songs: request.songs, albumId: request.albumId)
            revision += 1
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tag).foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Text(familyCaption(tag))
                        if let count { Text("\(count) músicas") }
                        if fromFile { Text("tag do arquivo") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if on {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(fromFile ? Color.secondary : Color.accentColor)
                } else {
                    Image(systemName: "circle").foregroundStyle(.tertiary)
                }
            }
        }
        .disabled(fromFile)
    }
}
