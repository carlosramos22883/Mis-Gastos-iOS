import SwiftUI

/// Despensa: artículos («Cereal») con lo que hay en casa (sumar, restar, «se está acabando», «se acabó»), su opción
/// favorita y dónde conviene; escanear y crear.
struct DespensaView: View {
    @State private var articulos: [Articulo] = []
    @State private var pestana = "todos"
    @State private var faltan = 0
    @State private var porVencer = 0
    @State private var busqueda = ""
    @State private var cargando = true
    @State private var error: String?
    @State private var aviso: String?
    @State private var enviando: Int?
    @State private var escaneando = false
    @State private var nuevo = false
    @State private var nuevaOpcion: NuevaOpcion?
    @State private var abrir: Int?

    struct NuevaOpcion: Identifiable { let codigo: String; var id: String { codigo } }

    var body: some View {
        let b = busqueda.trimmingCharacters(in: .whitespaces)
        let lista = articulos.filter { a in
            b.isEmpty || a.nombre.localizedCaseInsensitiveContains(b) || a.opciones.contains { $0.nombreCompleto.localizedCaseInsensitiveContains(b) || ($0.codigoBarras?.contains(b) ?? false) }
        }
        List {
            Section {
                Picker("Mostrar", selection: $pestana) {
                    Text("Todos").tag("todos"); Text(faltan > 0 ? "Faltan (\(faltan))" : "Faltan").tag("faltan"); Text("Ya no los compro").tag("archivados")
                }.pickerStyle(.segmented)
                if porVencer > 0 && pestana != "archivados" {
                    Text(porVencer == 1 ? "Algo vence pronto o ya venció." : "\(porVencer) cosas vencen pronto o ya vencieron.").font(.caption).foregroundStyle(Semantica.aviso)
                }
            }
            if cargando && articulos.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error, articulos.isEmpty {
                ErrorConReintento(mensaje: error) { Task { await cargar() } }
            } else if lista.isEmpty {
                Text(!busqueda.isEmpty ? "Nada coincide con la búsqueda." : pestana == "faltan" ? "No falta nada. La despensa está completa."
                     : pestana == "archivados" ? "No hay nada archivado." : "Aún no tienes nada en la despensa. Agrega lo que compras (cereal, soda…) y a cada uno las marcas que aceptas.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(lista) { a in
                    NavigationLink(value: RutaDespensa.articulo(a.id)) { fila(a) }
                }
            }
        }
        .searchable(text: $busqueda, prompt: "Cereal, Zucaritas o el código")
        .navigationTitle("Despensa")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { escaneando = true } label: { Image(systemName: "barcode.viewfinder") }.accessibilityLabel("Escanear código de barras")
                NavigationLink(value: RutaDespensa.tiendas) { Image(systemName: "storefront") }.accessibilityLabel("Tiendas")
                NavigationLink(value: RutaDespensa.compras) { Image(systemName: "cart") }.accessibilityLabel("Lista de compras")
                Button { nuevo = true } label: { Image(systemName: "plus") }.accessibilityLabel("Agregar a la despensa")
            }
        }
        .task { await cargar() }
        .onChange(of: pestana) { _, _ in articulos = []; cargando = true; Task { await cargar() } }
        .refreshable { await cargar() }
        .sheet(isPresented: $escaneando) { EscanerCodigo { codigo in Task { await alEscanear(codigo) } } }
        .sheet(isPresented: $nuevo, onDismiss: { Task { await cargar() } }) { NavigationStack { ArticuloView(id: nil) } }
        .sheet(item: $nuevaOpcion, onDismiss: { Task { await cargar() } }) { n in NavigationStack { ProductoView(id: nil, codigoInicial: n.codigo, articuloInicial: nil) } }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) { Button("OK") {} }
        .navigationDestination(item: $abrir) { id in ArticuloView(id: id) }
    }

    private func fila(_ a: Articulo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Avatar(url: a.fotoUrl, nombre: a.nombre, tamano: 56, cuadrado: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.nombre).font(.headline)
                    Text(a.opciones.isEmpty ? "Sin opciones: agrégale las marcas que aceptas" : a.opciones.count == 1 ? a.opciones[0].nombreOpcion : "\(a.opciones.count) opciones · ★ \(a.opciones[0].nombreOpcion)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    HStack(spacing: 6) {
                        if a.basico { Insignia(texto: "Básico", color: .accentColor) }
                        if let e = a.estado, e.falta { Insignia(texto: "Falta · comprar \(e.porComprar)", color: Semantica.egreso) }
                        if let v = a.estado?.vencimiento, v.aviso { Insignia(texto: v.texto, color: Semantica.aviso) }
                    }
                }
            }
            if let s = a.sugerida {
                Text("Conviene: " + (a.opciones.count > 1 ? "\(s.opcion) en " : "") + "\(s.tienda), \(Formato.dinero(s.precio))" + (s.porMedida.map { " (\($0))" } ?? ""))
                    .font(.caption.weight(.medium)).foregroundStyle(Semantica.ingreso)
            }
            if a.activo, let e = a.estado {
                HStack(spacing: 10) {
                    Text("En casa").font(.caption).foregroundStyle(.secondary)
                    Button { Task { await ajustar(a, "restar") } } label: { Image(systemName: "minus.circle.fill") }.disabled(enviando == a.id || (e.enCasa ?? 0) == 0)
                    Text(e.enCasa.map(String.init) ?? "?").font(.headline)
                    Button { Task { await ajustar(a, "sumar") } } label: { Image(systemName: "plus.circle.fill") }.disabled(enviando == a.id)
                    if let ideal = a.cantidadIdeal { Text("de \(ideal)").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Button(e.porAcabarse ? "Se está acabando ✓" : "Se está acabando") { Task { await ajustar(a, "por_acabarse", e.porAcabarse ? "0" : "1") } }
                        .font(.caption).tint(Semantica.aviso)
                    if e.enCasa != 0 { Button("Se acabó") { Task { await ajustar(a, "se_acabo") } }.font(.caption).tint(Semantica.egreso) }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func cargar() async {
        var filtros: [String: String?] = [:]
        if pestana == "faltan" { filtros["faltan"] = "1" }
        if pestana == "archivados" { filtros["archivados"] = "1" }
        do {
            let r: ListaArticulos = try await API.shared.get("/articulos", filtros)
            articulos = r.data; faltan = r.meta.resumen.faltan; porVencer = r.meta.resumen.porVencer; error = nil
        } catch { self.error = error.localizedDescription }
        cargando = false
    }

    private func ajustar(_ a: Articulo, _ accion: String, _ valor: String? = nil) async {
        enviando = a.id
        defer { enviando = nil }
        do {
            let r: EstadoRespuesta = try await API.shared.patch("/articulos/\(a.id)/despensa", DespensaBody(accion: accion, valor: valor))
            if let i = articulos.firstIndex(where: { $0.id == a.id }) { articulos[i].estado = r.estado }
        } catch { aviso = error.localizedDescription }
    }

    /// Si el código es de una opción se abre su artículo; si no, se crea una opción con ese código.
    private func alEscanear(_ codigo: String) async {
        if let r: Envoltura<Producto> = try? await API.shared.get("/productos/codigo/\(codigo)") {
            abrir = r.data.articuloId
        } else {
            nuevaOpcion = NuevaOpcion(codigo: codigo)
        }
    }
}

extension String {
    func ifEmpty(_ otro: String) -> String { isEmpty ? otro : self }
}

/// Rutas del módulo (en su propio NavigationStack de la pestaña donde se abra).
enum RutaDespensa: Hashable {
    case articulo(Int)
    case producto(Int)
    case tiendas
    case compras
    case lista(Int)
}

extension View {
    func destinosDespensa() -> some View {
        navigationDestination(for: RutaDespensa.self) { ruta in
            switch ruta {
            case .articulo(let id): ArticuloView(id: id)
            case .producto(let id): ProductoView(id: id, codigoInicial: nil, articuloInicial: nil)
            case .tiendas: TiendasView()
            case .compras: ComprasView()
            case .lista(let id): ListaCompraView(id: id)
            }
        }
    }
}
