//
//  LibraryScreen.swift
//  Biblioteca: grilla o lista de lo detectado, filtro por origen, búsqueda y
//  ficha lateral del juego seleccionado (ruta real, perfil y lanzamiento).
//

import SwiftUI
import AppKit

struct LibraryScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    private enum Layout { case grid, list }
    @State private var layout: Layout = .grid
    @State private var filter: GameSource? = nil
    @State private var query = ""
    @State private var selected: String? = nil

    private var lib: GameLibrary { model.library }

    private var filtered: [Game] {
        lib.games.filter { g in
            guard !g.hidden else { return false }
            if let filter, g.source != filter { return false }
            if !query.isEmpty,
               !g.name.localizedCaseInsensitiveContains(query) { return false }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            toolbar
            HStack(alignment: .top, spacing: 14) {
                gamesArea
                if let id = selected, let game = lib.games.first(where: { $0.id == id }) {
                    GameDetail(model: model, game: game, onClose: { selected = nil })
                        .frame(width: 300)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Barra de filtros

    private var toolbar: some View {
        HStack(spacing: 10) {
            IconGroup {
                IconButton(symbol: "square.grid.2x2", help: "Vista de grilla",
                           active: layout == .grid) { layout = .grid }
                IconButton(symbol: "list.bullet", help: "Vista de lista",
                           active: layout == .list) { layout = .list }
            }

            GHSegmented(selection: $filter, options: filterOptions, fill: false)

            Spacer(minLength: 8)

            IconButton(symbol: "arrow.clockwise",
                       help: lib.scanning ? "Escaneando…" : "Volver a escanear",
                       busy: lib.scanning) { lib.scan() }
            IconButton(symbol: "photo.on.rectangle",
                       help: "Buscar carátulas y datos en Steam",
                       busy: !lib.fetchingArt.isEmpty) { lib.fetchAllMissingArtwork() }
            IconButton(symbol: "plus", help: "Agregar juego o ejecutable…",
                       prominent: true) { lib.addManually() }

            HStack(spacing: 8) {
                Circle().strokeBorder(t.tx.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 11, height: 11)
                TextField("Buscar", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(width: 212)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.sunk)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(t.bd, lineWidth: Theme.hairline)))
        }
    }

    /// Solo se ofrecen los orígenes que existen de verdad en esta máquina.
    private var filterOptions: [(value: GameSource?, label: String)] {
        let present = Set(lib.games.map(\.source))
        return [(value: nil, label: "Todos")] + GameSource.allCases
            .filter { present.contains($0) }
            .map { (value: $0 as GameSource?, label: $0.label) }
    }

    // MARK: - Área de juegos

    @ViewBuilder
    private var gamesArea: some View {
        if filtered.isEmpty {
            emptyState
        } else {
            ScrollView {
                if layout == .grid {
                    // Celdas algo más estrechas: las carátulas de Steam son
                    // verticales (600×900) y así se ven en su proporción.
                    let cols = [GridItem(.adaptive(minimum: 150, maximum: 185), spacing: 14)]
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(filtered) { game in
                            GameCard(model: model, game: game,
                                     selected: selected == game.id) { select(game) }
                        }
                    }
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { game in
                            GameRow(model: model, game: game,
                                    selected: selected == game.id) { select(game) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func select(_ game: Game) {
        selected = selected == game.id ? nil : game.id
        if selected != nil { lib.computeSize(game) }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(lib.scanning ? "Buscando juegos…" : "No hay juegos que mostrar")
                .font(.system(size: 14, weight: .medium))
            Text(lib.games.isEmpty
                 ? "Se buscan `.app` de categoría juegos, las librerías de Steam (incluidos volúmenes externos) y los bottles de CrossOver. Lo que no se detecte se puede añadir a mano."
                 : "Ningún juego coincide con el filtro o la búsqueda.")
                .font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.5))
                .multilineTextAlignment(.center).frame(maxWidth: 420)
            HStack(spacing: 8) {
                GHButton(title: "Escanear ahora", kind: .primary) { lib.scan() }
                GHButton(title: "Agregar a mano…") { lib.addManually() }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Tarjeta (grilla)

private struct GameCard: View {
    @ObservedObject var model: AppModel
    let game: Game
    let selected: Bool
    let onSelect: () -> Void
    @Environment(\.theme) private var t
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let cover = game.cover {
                    // Carátula real: llena la celda recortando lo que sobre.
                    Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(LinearGradient(
                        colors: [Color(nsColor: game.source.tint).opacity(0.55), t.sunk],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    if model.library.fetchingArt.contains(game.id) {
                        ProgressView().controlSize(.small)
                    } else if let icon = game.icon {
                        Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 56, height: 56)
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                    } else {
                        Text(game.name.prefix(1).uppercased())
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                if model.library.isRunning(game) {
                    HStack(spacing: 5) {
                        Circle().fill(.white).frame(width: 5, height: 5)
                        Text("EN EJECUCIÓN")
                            .font(.system(size: 9, weight: .semibold)).tracking(0.4)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 7).fill(t.goodDot))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                }
                Pill(text: game.source.label, color: Color(nsColor: game.source.tint).opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(8)
            }
            // 2:3, la proporción de las carátulas de Steam.
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .clipped()

            VStack(alignment: .leading, spacing: 5) {
                Text(game.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(game.exists ? game.subtitleOrPath : "No encontrado")
                        .font(.system(size: 10.5))
                        .foregroundColor(game.exists ? t.tx.opacity(0.42) : t.warn)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    playButton
                }
            }
            .padding(.horizontal, 11).padding(.top, 9).padding(.bottom, 11)
        }
        .background(RoundedRectangle(cornerRadius: Theme.rTile, style: .continuous)
            .fill(hovering ? t.p2 : t.p1))
        .overlay(RoundedRectangle(cornerRadius: Theme.rTile, style: .continuous)
            .strokeBorder(selected ? t.acL : t.bd, lineWidth: selected ? 1.5 : Theme.hairline))
        .clipShape(RoundedRectangle(cornerRadius: Theme.rTile, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .contextMenu { GameMenu(model: model, game: game) }
    }

    private var playButton: some View {
        PlayButton(model: model, game: game, size: 10.5)
    }
}

/// «Jugar» mientras no corre; «Activo» (y trae al frente) mientras corre.
private struct PlayButton: View {
    @ObservedObject var model: AppModel
    let game: Game
    var size: CGFloat = 11.5
    @Environment(\.theme) private var t

    private var running: Bool { model.library.isRunning(game) }

    var body: some View {
        HStack(spacing: 5) {
            if running { Circle().fill(.white).frame(width: 5, height: 5) }
            Text(running ? "Activo" : "Jugar")
                .font(.system(size: size, weight: .semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, running ? 9 : 12).padding(.vertical, size > 11 ? 6 : 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(running ? t.goodDot : t.ac))
        .contentShape(Rectangle())
        .onTapGesture { running ? model.library.activate(game) : model.launch(game) }
        .help(running ? "Traer el juego al frente" : "Lanzar el juego")
    }
}

// MARK: - Fila (lista)

private struct GameRow: View {
    @ObservedObject var model: AppModel
    let game: Game
    let selected: Bool
    let onSelect: () -> Void
    @Environment(\.theme) private var t

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let cover = game.cover {
                    Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill)
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: game.source.tint).opacity(0.45))
                    if let icon = game.icon {
                        Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 30, height: 30)
                    }
                }
            }
            .frame(width: 38, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(game.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Pill(text: game.source.label, color: Color(nsColor: game.source.tint).opacity(0.85))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            column("Tamaño", game.sizeBytes.map(Fmt.bytes) ?? "—", width: 78)
            column("Jugado", game.playedText, width: 86)
            column("Última vez", game.lastPlayedText, width: 76)

            PlayButton(model: model, game: game)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.p1))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(selected ? t.acL : t.bd, lineWidth: selected ? 1.5 : Theme.hairline))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .contextMenu { GameMenu(model: model, game: game) }
    }

    private func column(_ label: String, _ value: String, width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(label.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(0.5)
                .foregroundColor(t.tx.opacity(0.4))
            Text(value).font(Theme.mono(11.5, .medium))
        }
        .frame(width: width, alignment: .trailing)
    }
}

private struct GameMenu: View {
    @ObservedObject var model: AppModel
    let game: Game
    var body: some View {
        Button("Jugar") { model.launch(game) }
        Button("Mostrar en el Finder") { model.library.revealInFinder(game) }
        Button("Calcular tamaño") { model.library.computeSize(game) }
        Divider()
        Button("Quitar de la biblioteca", role: .destructive) { model.library.remove(game) }
    }
}

// MARK: - Ficha lateral

private struct GameDetail: View {
    @ObservedObject var model: AppModel
    let game: Game
    let onClose: () -> Void
    @Environment(\.theme) private var t

    private var profile: GameProfile { model.profiles.profile(for: game.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                cover
                header
                path
                info
                matching
                profileControls
                if game.launchIsRisky { riskNote }
                actions
            }
            .padding(16)
        }
        .background(RoundedRectangle(cornerRadius: Theme.rCard, style: .continuous)
            .fill(LinearGradient(colors: [t.p2, t.p1], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: Theme.rCard, style: .continuous)
                .strokeBorder(t.bd, lineWidth: Theme.hairline)))
    }

    private var cover: some View {
        ZStack {
            if let art = game.cover {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color(nsColor: game.source.tint).opacity(0.6), t.sunk],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                if model.library.fetchingArt.contains(game.id) {
                    ProgressView().controlSize(.small)
                } else if let icon = game.icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 76, height: 76)
                        .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                }
            }
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Estado de la coincidencia con Steam y cómo arreglarla.
    ///
    /// El emparejamiento por nombre falla con lanzadores y utilidades, así que
    /// aquí se ve qué se aplicó y se puede cambiar a mano.
    private var matching: some View {
        let suggestions = model.library.pendingMatches[game.id] ?? []
        let busy = model.library.fetchingArt.contains(game.id)
        return VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(t.bd)
            HStack {
                Text("Datos de Steam").font(.system(size: 11.5))
                    .foregroundColor(t.tx.opacity(0.6))
                Spacer()
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(game.matchNote ?? "Sin buscar")
                        .font(.system(size: 10.5))
                        .foregroundColor(game.coverPath == nil ? t.warn : t.tx.opacity(0.7))
                }
            }

            if !suggestions.isEmpty {
                Text("Elige cuál es:")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                ForEach(suggestions.prefix(4)) { match in
                    Text(match.name)
                        .font(.system(size: 11.5)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(t.p2b))
                        .contentShape(Rectangle())
                        .onTapGesture { model.library.confirmMatch(match, for: game) }
                }
            }

            HStack(spacing: 8) {
                GHButton(title: game.coverPath == nil ? "Buscar carátula" : "Buscar de nuevo",
                         fill: true) {
                    model.library.fetchArtwork(for: game, force: true)
                }
                if game.coverPath != nil {
                    IconButton(symbol: "trash", help: "Quitar carátula y datos") {
                        model.library.clearArtwork(for: game)
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(game.name).font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Circle().fill(t.p2b).frame(width: 22, height: 22)
                    .overlay(Text("×").font(.system(size: 13)).foregroundColor(t.tx.opacity(0.7)))
                    .onTapGesture(perform: onClose)
            }
            HStack(spacing: 7) {
                Pill(text: game.source.label, color: Color(nsColor: game.source.tint).opacity(0.85))
                if let appID = game.appID {
                    Text("appid \(appID)").font(.system(size: 10.5))
                        .foregroundColor(t.tx.opacity(0.5))
                }
            }
        }
    }

    private var path: some View {
        Text(game.path)
            .font(.system(size: 10, design: .monospaced))
            .foregroundColor(t.txDim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.sunk))
            .textSelection(.enabled)
    }

    private var info: some View {
        VStack(spacing: 8) {
            infoRow("Tamaño en disco", game.sizeBytes.map(Fmt.bytes) ?? "calculando…")
            infoRow("Tiempo jugado", game.playedText)
            infoRow("Última vez", game.lastPlayedText)
            if let bottle = game.bottle { infoRow("Bottle", bottle) }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.6))
            Spacer()
            Text(value).font(Theme.mono(11.5, .medium)).lineLimit(1)
        }
    }

    private var profileControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(t.bd)
            SettingRow(label: "Perfil de ventilador") {
                Menu(profile.fanMode.label) {
                    ForEach(FanMode.allCases) { mode in
                        Button(mode.label) { edit { $0.fanMode = mode } }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            SettingRow(label: "Metal HUD al lanzar") {
                GHSwitch(on: bind(\.enableMetalHUD))
            }
            SettingRow(label: "Mostrar overlay al lanzar") {
                GHSwitch(on: bind(\.showOverlay))
            }
            SettingRow(label: "Iniciar captura al lanzar") {
                GHSwitch(on: bind(\.startCapture))
            }
        }
    }

    private var riskNote: some View {
        Text("Steam dentro de un bottle: se enruta steam://run por la CLI de CrossOver. Si falla, se abre el Steam del bottle y eliges el juego ahí.")
            .font(.system(size: 11)).lineSpacing(2)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                .fill(t.warn.opacity(0.13))
                .overlay(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                    .strokeBorder(t.warn.opacity(0.32), lineWidth: Theme.hairline)))
    }

    private var actions: some View {
        let running = model.library.isRunning(game)
        return HStack(spacing: 8) {
            GHButton(title: running ? "Traer al frente" : "Jugar", kind: .primary, fill: true) {
                running ? model.library.activate(game) : model.launch(game)
            }
            GHButton(title: "Finder") { model.library.revealInFinder(game) }
        }
        .padding(.top, 4)
    }

    private func bind(_ key: WritableKeyPath<GameProfile, Bool>) -> Binding<Bool> {
        Binding(get: { profile[keyPath: key] },
                set: { new in edit { $0[keyPath: key] = new } })
    }

    private func edit(_ change: (inout GameProfile) -> Void) {
        var p = profile
        change(&p)
        model.profiles.save(p)
    }
}

private extension Game {
    /// En V1 no hay metadatos: si no hay año/género, se enseña dónde vive.
    var subtitleOrPath: String {
        let s = subtitle
        return s.isEmpty ? (path as NSString).deletingLastPathComponent : s
    }
}
