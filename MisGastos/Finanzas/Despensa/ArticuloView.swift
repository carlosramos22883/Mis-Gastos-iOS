import SwiftUI

/// Un artículo de la despensa («Cereal»): sus opciones en orden de preferencia (la favorita primero), dónde conviene y
/// sus datos (categoría, lo que hay en casa, margen por la favorita). id nil = nuevo.
struct ArticuloView: View {
    let id: Int?

    @Environment(\.dismiss) private var cerrar
    private let comunes = Comunes.shared
    @State private var articulo: Articulo?
    @State private var cargando = true
    @State private var error: String?
    @State private var aviso: String?
    @State private var errores: [String: String] = [:]
    @State private var guardando = false
    @State private var ordenando = false
    @State private var confirmarEliminar = false
    @State private var nuevaOpcion = false

    // Formulario
    @State private var nombre = ""
    @State private var categoria: Int?
    @State private var importancia = "basico"
    @State private var duracion = "duradero"
    @State private var ideal = ""
    @State private var avisar = ""
    @State private var enCasa = ""
    @State private var vence: Date?
    @State private var margen = ""
    @State private var notas = ""
    @State private var activo = true

    private var valores: ValoresDespensa? { comunes.catalogos?.despensa }

    var body: some View {
        Form {
            if cargando {
                ProgressView().frame(maxWidth: .infinity)
            } else if let error {
                ErrorConReintento(mensaje: error) { Task { await cargar() } }
            } else {
                if let a = articulo {
                    opciones(a)
                    donde(a)
                } else {
                    Text("Escribe lo que se acaba en casa, en general: «Cereal», «Soda», «Papel higiénico». Después le agregas las marcas y presentaciones que aceptas.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                formulario
                if articulo != nil { Section { Button("Eliminar", role: .destructive) { confirmarEliminar = true } } }
            }
        }
        .navigationTitle(articulo?.nombre ?? "Agregar a la despensa")
        .toolbar {
            if id == nil && articulo == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
            ToolbarItem(placement: .confirmationAction) { Button(guardando ? "Guardando…" : "Guardar") { Task { await guardar() } }.disabled(guardando || cargando) }
        }
        .task { await cargar() }
        .sheet(isPresented: $nuevaOpcion, onDismiss: { Task { await cargar() } }) {
            if let a = articulo { NavigationStack { ProductoView(id: nil, codigoInicial: nil, articuloInicial: a.id) } }
        }
        .confirmationDialog("¿Eliminar \(articulo?.nombre ?? "")?", isPresented: $confirmarEliminar, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { Task { await eliminar() } }
        } message: { Text("Se borra con sus opciones. Si tiene historial de precios o compras, se archiva en «Ya no los compro».") }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) { Button("OK") {} }
    }

    private func opciones(_ a: Articulo) -> some View {
        Section {
            if a.opciones.isEmpty { Text("Agrega las marcas o presentaciones que aceptas (ej. Zucaritas, Choco Krispis…).").font(.caption).foregroundStyle(.secondary) }
            ForEach(Array(a.opciones.enumerated()), id: \.element.id) { i, o in
                HStack(spacing: 10) {
                    if a.opciones.count > 1 {
                        VStack(spacing: 6) {
                            Button { Task { await mover(i, -1) } } label: { Image(systemName: "chevron.up") }.disabled(ordenando || i == 0).accessibilityLabel("Subir \(o.nombreOpcion)")
                            Button { Task { await mover(i, 1) } } label: { Image(systemName: "chevron.down") }.disabled(ordenando || i == a.opciones.count - 1).accessibilityLabel("Bajar \(o.nombreOpcion)")
                        }.buttonStyle(.borderless)
                    }
                    NavigationLink(value: RutaDespensa.producto(o.id)) {
                        HStack(spacing: 10) {
                            Avatar(url: o.fotoUrl, nombre: o.nombreOpcion, tamano: 44, cuadrado: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((i == 0 && a.opciones.count > 1 ? "★ " : "") + o.nombreOpcion).fontWeight(.semibold)
                                Text(o.mejorPrecio.map { "\(Formato.dinero($0.precio)) en \($0.tienda)" + ($0.porMedida.map { " · \($0)" } ?? "") + " · \($0.cuando)" } ?? "Sin precios")
                                    .font(.caption).foregroundStyle(.secondary)
                                if a.opciones.count > 1 && a.sugerida?.productoId == o.id { Insignia(texto: "Conviene", color: Semantica.ingreso) }
                            }
                        }
                    }
                }
            }
            Button("Agregar opción") { nuevaOpcion = true }
        } header: { Text(a.opciones.count > 1 ? "Opciones · tu favorita primero" : "Opciones") }
    }

    @ViewBuilder private func donde(_ a: Articulo) -> some View {
        let precios = a.precios ?? []
        if !precios.isEmpty {
            Section("Dónde conviene") {
                if let s = a.sugerida {
                    Text("Conviene " + (a.opciones.count > 1 ? "\(s.opcion) en " : "") + "\(s.tienda): \(Formato.dinero(s.precio))" + (s.porMedida.map { " (\($0))" } ?? ""))
                        .fontWeight(.semibold).foregroundStyle(Semantica.ingreso)
                    if let m = a.margen, m > 0 { Text("Prefieres la de más arriba si cuesta hasta \(m) % más.").font(.caption).foregroundStyle(.secondary) }
                }
                ForEach(Array(precios.enumerated()), id: \.offset) { _, p in
                    HStack {
                        Text([a.opciones.count > 1 ? p.opcion : nil, p.tienda, p.porMedida].compactMap { $0 }.joined(separator: " · ")).lineLimit(2)
                        Spacer()
                        Text("\(Formato.dinero(p.precio))  \(p.cuando)").foregroundStyle(p.viejo ? Semantica.aviso : .secondary)
                    }
                    .font(.caption.weight(p.sugerida ? .semibold : .regular)).foregroundStyle(p.sugerida ? Semantica.ingreso : .secondary)
                }
            }
        }
    }

    @ViewBuilder private var formulario: some View {
        Section {
            TextField("¿Qué es? (ej. Cereal)", text: $nombre)
            ErrorCampo(texto: errores["nombre"])
            Picker("Categoría", selection: $categoria) {
                ForEach(comunes.catalogos?.categoriasDespensa ?? []) { Text($0.nombre).tag(Optional($0.id)) }
            }
            Picker("Importancia", selection: $importancia) { ForEach((valores?.importancias ?? [:]).sorted(by: { $0.key < $1.key }), id: \.key) { Text($0.value).tag($0.key) } }
            Picker("Duración", selection: $duracion) { ForEach((valores?.duraciones ?? [:]).sorted(by: { $0.key < $1.key }), id: \.key) { Text($0.value).tag($0.key) } }
        } header: { Text(articulo == nil ? "" : "Datos") }
        Section("Lo que hay en casa") {
            LabeledContent("Cantidad ideal") { TextField("0", text: $ideal).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
            ErrorCampo(texto: errores["cantidad_ideal"])
            LabeledContent("Avisar cuando queden") { TextField("0", text: $avisar).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
            ErrorCampo(texto: errores["avisar_cuando"])
            LabeledContent("Hay en casa") { TextField("sin contar", text: $enCasa).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
            if duracion == "perecedero" {
                Toggle("Tiene fecha de vencimiento", isOn: Binding(get: { vence != nil }, set: { vence = $0 ? (vence ?? Date()) : nil }))
                if let v = vence { DatePicker("Vence el", selection: Binding(get: { v }, set: { vence = $0 }), displayedComponents: .date) }
            }
        }
        Section {
            LabeledContent("Pago hasta % más por la de arriba") { TextField("0", text: $margen).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
            ErrorCampo(texto: errores["margen"])
            TextField("Notas", text: $notas, axis: .vertical)
            if articulo != nil { Toggle("Lo sigo comprando", isOn: $activo) }
        } footer: {
            Text("Margen vacío: siempre la más barata (si empatan, la de más arriba). Con 10, cada opción le gana a la de abajo si no cuesta más de 10 % más (comparando por gramo o litro).")
        }
    }

    // MARK: - Datos

    private func cargar() async {
        await comunes.cargarCatalogos()
        if let id = articulo?.id ?? id {
            do { let r: Envoltura<Articulo> = try await API.shared.get("/articulos/\(id)"); llenar(r.data, formulario: articulo == nil); error = nil } catch { self.error = error.localizedDescription }
        } else if categoria == nil {
            categoria = comunes.catalogos?.categoriasDespensa?.first?.id
        }
        cargando = false
    }

    private func llenar(_ a: Articulo, formulario: Bool = true) {
        articulo = a
        guard formulario else { return }
        nombre = a.nombre; categoria = a.categoriaDespensaId; importancia = a.importancia; duracion = a.duracion
        ideal = a.cantidadIdeal.map(String.init) ?? ""; avisar = a.avisarCuando.map(String.init) ?? ""; enCasa = a.estado?.enCasa.map(String.init) ?? ""
        vence = a.estado?.venceEl.flatMap { Date(iso: $0) }; margen = a.margen.map(String.init) ?? ""; notas = a.notas ?? ""; activo = a.activo
    }

    private var cuerpo: ArticuloBody {
        let n = notas.trimmingCharacters(in: .whitespaces)
        return ArticuloBody(nombre: nombre.trimmingCharacters(in: .whitespaces), categoriaDespensaId: categoria, importancia: importancia, duracion: duracion,
                            cantidadIdeal: Int(ideal), avisarCuando: Int(avisar), enCasa: Int(enCasa), venceEl: duracion == "perecedero" ? vence.map(Formato.texto) : nil,
                            margen: Int(margen), notas: n.isEmpty ? nil : n, activo: activo)
    }

    private func guardar() async {
        guardando = true; errores = [:]
        defer { guardando = false }
        do {
            let nuevo = articulo == nil
            let r: Envoltura<Articulo> = nuevo ? try await API.shared.post("/articulos", cuerpo) : try await API.shared.put("/articulos/\(articulo!.id)", cuerpo)
            llenar(r.data)
            aviso = nuevo ? "Listo. Ahora agrégale las marcas o presentaciones que aceptas." : "Guardado."
        } catch let f as FallaAPI { errores = f.campos; aviso = f.mensaje } catch { aviso = error.localizedDescription }
    }

    /// Sube (-1) o baja (+1) una opción en el orden de preferencia.
    private func mover(_ i: Int, _ paso: Int) async {
        guard let a = articulo, a.opciones.indices.contains(i + paso) else { return }
        var ids = a.opciones.map(\.id)
        ids.swapAt(i, i + paso)
        ordenando = true
        defer { ordenando = false }
        do { let r: Envoltura<Articulo> = try await API.shared.put("/articulos/\(a.id)/orden", OrdenBody(productos: ids)); articulo = r.data }
        catch { aviso = error.localizedDescription }
    }

    private func eliminar() async {
        guard let a = articulo else { return }
        do {
            let r: EliminadoRespuesta = try await API.shared.borrarDevolviendo("/articulos/\(a.id)")
            if !r.eliminado { aviso = "Tenía historial: quedó en «Ya no los compro»." }
            cerrar()
        } catch { aviso = error.localizedDescription }
    }
}
