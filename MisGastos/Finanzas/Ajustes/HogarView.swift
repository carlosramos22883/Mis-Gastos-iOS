import SwiftUI

/// Hogar (como la web): nombre, miembros, invitaciones enviadas y recibidas, salir y quitar miembros.
struct HogarView: View {
    @State private var hogar: Hogar?
    @State private var error: String?
    @State private var nombre = ""
    @State private var email = ""
    @State private var errores: [String: String] = [:]
    @State private var ocupado = false
    @State private var aviso: String?
    @State private var pregunta: Pregunta?
    private let comunes = Comunes.shared

    /// Una confirmación pendiente: título, texto, botón y la acción.
    struct Pregunta: Identifiable {
        let id = UUID()
        let titulo: String, texto: String, accion: String
        let hacer: () async throws -> Void
        let listo: String
    }

    var body: some View {
        Group {
            if let h = hogar { contenido(h) }
            else if let error { ErrorConReintento(mensaje: error) { Task { await cargar() } } }
            else { ProgressView() }
        }
        .navigationTitle("Hogar")
        .navigationBarTitleDisplayMode(.inline)
        .task { await cargar() }
        .refreshable { await cargar() }
        .confirmationDialog(pregunta?.titulo ?? "", isPresented: Binding(get: { pregunta != nil }, set: { if !$0 { pregunta = nil } }), titleVisibility: .visible, presenting: pregunta) { p in
            Button(p.accion, role: .destructive) { Task { await hacer(p.listo, p.hacer) } }
        } message: { p in Text(p.texto) }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) { Button("OK") {} }
    }

    @ViewBuilder
    private func contenido(_ h: Hogar) -> some View {
        List {
            ForEach(h.invitacionesRecibidas ?? []) { i in
                Section {
                    Text("\(i.invitadoPor ?? "Alguien") te invitó a unirte a «\(i.hogar)».").fontWeight(.semibold)
                    Text(h.miembros.count == 1 ? "Lo que tienes registrado se sumará a ese hogar." : "Tus registros se quedarán en tu hogar actual.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Button("Rechazar") {
                            pregunta = Pregunta(titulo: "¿Rechazar invitación?", texto: "No te unirás a «\(i.hogar)».", accion: "Rechazar",
                                                hacer: { try await API.shared.enviar("POST", "/hogar/invitaciones/\(i.id)/rechazar") }, listo: "Invitación rechazada.")
                        }.buttonStyle(.bordered)
                        Button("Unirme") {
                            pregunta = Pregunta(titulo: "¿Unirte al hogar?", texto: "Compartirás el efectivo, las cuentas, las tarjetas y los compromisos de «\(i.hogar)».", accion: "Unirme",
                                                hacer: { try await API.shared.enviar("POST", "/hogar/invitaciones/\(i.id)/aceptar") }, listo: "Ahora eres parte de «\(i.hogar)».")
                        }.buttonStyle(.borderedProminent)
                    }.disabled(ocupado)
                }
            }

            Section {
                if h.esAdministrador {
                    TextField("Nombre del hogar", text: $nombre)
                    ErrorCampo(texto: errores["nombre"])
                    if nombre.trimmingCharacters(in: .whitespaces) != h.nombre {
                        Button("Guardar nombre") { Task { await renombrar() } }.disabled(ocupado)
                    }
                }
            } header: { Text(h.esAdministrador ? "Nombre del hogar" : h.nombre) } footer: {
                Text("Los miembros comparten un solo fondo: efectivo, ciclo (corte el día \(h.fechaCorteDia == 31 ? "último" : "\(h.fechaCorteDia)")), categorías, compromisos, cuentas y tarjetas. Cada movimiento guarda quién lo hizo, y cada cuenta o tarjeta su titular.")
            }

            Section("Miembros") {
                ForEach(h.miembros) { m in
                    let soyYo = m.id == comunes.usuario?.id
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Avatar(url: Formato.urlAvatar(m.avatar), nombre: m.nombre, tamano: 36)
                            VStack(alignment: .leading) {
                                Text(m.nombre + (soyYo ? " (tú)" : "")).fontWeight(.medium)
                                Text(m.email).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if m.esAdministrador { Text("Administra").font(.caption).foregroundStyle(.tint) }
                        }
                        if soyYo && h.miembros.count > 1 {
                            Button("Salir del hogar") {
                                pregunta = Pregunta(titulo: "¿Salir del hogar?", texto: "Lo registrado se queda en el hogar y tú empezarás con uno propio, vacío.", accion: "Salir",
                                                    hacer: { try await API.shared.enviar("POST", "/hogar/salir") }, listo: "Saliste del hogar: empiezas con uno propio.")
                            }.buttonStyle(.borderless).disabled(ocupado)
                        } else if !soyYo && h.esAdministrador {
                            Button("Quitar del hogar", role: .destructive) {
                                pregunta = Pregunta(titulo: "¿Quitar a \(m.nombre)?", texto: "Lo que registró se queda en el hogar.", accion: "Quitar",
                                                    hacer: { try await API.shared.borrar("/hogar/miembros/\(m.id)") }, listo: "\(m.nombre) ya no es parte del hogar.")
                            }.buttonStyle(.borderless).disabled(ocupado)
                        }
                    }
                }
            }

            if h.esAdministrador {
                Section("Invitar a alguien") {
                    TextField("Correo electrónico", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    ErrorCampo(texto: errores["email"])
                    Button("Enviar invitación") { Task { await invitar() } }.disabled(ocupado || email.trimmingCharacters(in: .whitespaces).isEmpty)
                    ForEach(h.invitacionesEnviadas ?? []) { i in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(i.email)
                                Text("Pendiente desde \(Formato.fechaCorta(i.fecha))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Cancelar", role: .destructive) {
                                pregunta = Pregunta(titulo: "¿Cancelar invitación?", texto: "A \(i.email).", accion: "Cancelar invitación",
                                                    hacer: { try await API.shared.borrar("/hogar/invitaciones/\(i.id)") }, listo: "Invitación cancelada.")
                            }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
    }

    private func cargar() async {
        do {
            let r: Envoltura<Hogar> = try await API.shared.get("/hogar")
            hogar = r.data; nombre = r.data.nombre; error = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Ejecuta una acción; si sale bien, avisa, refresca los datos comunes (cambió el hogar) y recarga.
    private func hacer(_ listo: String, _ accion: () async throws -> Void) async {
        ocupado = true; errores = [:]
        defer { ocupado = false }
        do {
            try await accion()
            aviso = listo; email = ""
            await comunes.cargar(refrescar: true)
            await cargar()
        } catch let f as FallaAPI { errores = f.campos; aviso = f.campos.values.first ?? f.mensaje } catch { aviso = error.localizedDescription }
    }

    private func renombrar() async {
        struct Cuerpo: Encodable { let nombre: String }
        let n = nombre.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { errores = ["nombre": "Escribe el nombre del hogar."]; return }
        await hacer("Nombre guardado.") { try await API.shared.enviar("PATCH", "/hogar", Cuerpo(nombre: n)) }
    }

    private func invitar() async {
        struct Cuerpo: Encodable { let email: String }
        let correo = email.trimmingCharacters(in: .whitespaces)
        await hacer("Invitación enviada a \(correo).") { try await API.shared.enviar("POST", "/hogar/invitaciones", Cuerpo(email: correo)) }
    }
}
