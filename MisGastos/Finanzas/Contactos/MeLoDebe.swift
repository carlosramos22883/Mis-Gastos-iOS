import SwiftUI

/// Un gasto ya registrado que se va a ligar a una deuda («Me lo debe»).
struct MeLoDebe: Identifiable {
    var id: String { "\(clase)-\(movimiento)" }
    /// efectivo | cuenta | tarjeta
    let clase: String
    let movimiento: Int
    let fecha: String
    let descripcion: String
    let monto: String
    let contactoId: Int?
}

/// «Me lo debe» (como en la web): liga un gasto ya registrado a una deuda nueva de un contacto.
/// Por el monto completo el gasto pasa a «Préstamos a terceros»; por una parte conserva su categoría.
struct FormularioMeLoDebe: View {
    let datos: MeLoDebe
    let alGuardar: (String) -> Void
    @Environment(\.dismiss) private var cerrar
    /// -1 = contacto nuevo (se escribe el nombre)
    @State private var contactoId: Int?
    @State private var nombreNuevo = ""
    @State private var descripcion = ""
    @State private var monto = ""
    @State private var comentario = ""
    @State private var errores: [String: String] = [:]
    @State private var error: String?
    @State private var guardando = false
    @State private var iniciado = false
    private let comunes = Comunes.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(Formato.fechaCorta(datos.fecha)) · \(datos.descripcion) · \(Formato.dinero(datos.monto))").foregroundStyle(.secondary)
                }
                Section {
                    Picker("¿Quién te lo debe?", selection: $contactoId) {
                        Text("Elige").tag(Int?.none)
                        ForEach(comunes.contactos.filter { $0.activo || $0.id == contactoId }) { Text($0.nombreCompleto).tag(Int?.some($0.id)) }
                        Text("Nuevo contacto…").tag(Int?.some(-1))
                    }
                    if contactoId == -1 { TextField("Nombre del contacto nuevo", text: $nombreNuevo) }
                    ErrorCampo(texto: errores["contacto_id"])
                    TextField("Descripción de la deuda", text: $descripcion)
                    ErrorCampo(texto: errores["descripcion"])
                    CampoMonto(etiqueta: "¿Cuánto te debe?", valor: $monto, error: errores["monto"])
                    TextField("Comentario (opcional)", text: $comentario, axis: .vertical)
                } footer: {
                    Text("Por el monto completo, el gasto pasa a «Préstamos a terceros» (deja de contar como gasto tuyo); por una parte, conserva su categoría. Desde ahora se modifica desde el contacto, y si eliminas la deuda el gasto se queda.")
                }
                if let error, errores.isEmpty { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Me lo debe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { Task { await guardar() } }.disabled(guardando) }
            }
            .task {
                guard !iniciado else { return }
                iniciado = true
                contactoId = datos.contactoId; descripcion = datos.descripcion; monto = datos.monto
                await comunes.cargar()
            }
        }
    }

    private func guardar() async {
        struct Cuerpo: Encodable { let contactoId: String; let descripcion: String; let monto: String; let comentario: String? }
        let nuevo = nombreNuevo.trimmingCharacters(in: .whitespaces)
        let quien: String? = contactoId == -1 ? (nuevo.isEmpty ? nil : "nuevo:\(nuevo)") : contactoId.map(String.init)
        var revisar: [String: String] = [:]
        if quien == nil { revisar["contacto_id"] = "Elige quién te debe." }
        if descripcion.trimmingCharacters(in: .whitespaces).isEmpty { revisar["descripcion"] = "Escribe la descripción." }
        if (Double(monto) ?? 0) <= 0 { revisar["monto"] = "Escribe cuánto te debe." }
        guard revisar.isEmpty, let quien else { errores = revisar; return }
        guardando = true; errores = [:]; error = nil
        defer { guardando = false }
        let texto = comentario.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await API.shared.enviar("POST", "/movimientos/\(datos.clase)/\(datos.movimiento)/deuda",
                                        Cuerpo(contactoId: quien, descripcion: descripcion.trimmingCharacters(in: .whitespaces), monto: monto, comentario: texto.isEmpty ? nil : texto))
            await comunes.refrescarListas() // pudo crearse un contacto nuevo
            alGuardar("Listo: queda como deuda de \(Formato.dinero(monto))."); cerrar()
        } catch let f as FallaAPI { errores = f.campos; error = f.mensaje } catch { self.error = error.localizedDescription }
    }
}
