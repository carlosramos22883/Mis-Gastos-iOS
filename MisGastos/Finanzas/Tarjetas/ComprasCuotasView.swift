import SwiftUI

private func num(_ t: String?) -> Double { Double(t ?? "") ?? 0 }

/// Todas las compras de tarjeta en cuotas: lo que se debe, el total, lo pagado y la próxima cuota de cada una.
struct ComprasCuotasView: View {
    @State private var datos: ComprasCuotas?
    @State private var error: String?
    @State private var todas = false

    var body: some View {
        ScrollView {
            if let d = datos {
                VStack(alignment: .leading, spacing: 12) {
                    Seccion("Lo que debo en cuotas") {
                        FilaValor(etiqueta: "Debo", valor: Formato.dinero(d.totales.debo), color: Semantica.egreso, negrita: true)
                        FilaValor(etiqueta: "Total de las compras", valor: Formato.dinero(d.totales.total))
                        FilaValor(etiqueta: "Ya pagado", valor: Formato.dinero(d.totales.pagado), color: Semantica.ingreso)
                        FilaValor(etiqueta: "Próximas cuotas", valor: Formato.dinero(d.totales.proximas))
                        Text("«Ya pagado» incluye las cuotas pagadas antes de registrar cada compra.").font(.caption).foregroundStyle(.secondary)
                    }
                    Picker("Mostrar", selection: $todas) { Text("Las que debo").tag(false); Text("También terminadas").tag(true) }.pickerStyle(.segmented)
                    if d.compras.isEmpty {
                        Text(todas ? "No hay compras en cuotas." : "No debes ninguna compra en cuotas.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 20)
                    }
                    ForEach(d.compras) { c in
                        NavigationLink(value: Ruta.compraCuotas(c.id)) { TarjetaCompra(c: c) }.buttonStyle(.plain)
                    }
                }.padding(16)
            } else if let error {
                ErrorConReintento(mensaje: error) { Task { await cargar() } }
            } else {
                ProgressView().padding(.top, 40)
            }
        }
        .background(Semantica.fondo)
        .navigationTitle("Compras en cuotas")
        .navigationBarTitleDisplayMode(.inline)
        .task { await cargar() }
        .refreshable { await cargar() }
        .onChange(of: todas) { _, _ in Task { await cargar() } }
    }

    private func cargar() async {
        error = nil
        do {
            let r: Envoltura<ComprasCuotas> = try await API.shared.get("/compras-en-cuotas", ["todas": todas ? "1" : nil])
            datos = r.data
        } catch { self.error = error.localizedDescription }
    }
}

private struct TarjetaCompra: View {
    let c: CompraCuotas

    var body: some View {
        Seccion(c.descripcion, accion: {
            Text(Formato.dinero(c.debo)).fontWeight(.semibold).foregroundStyle(num(c.debo) > 0 ? Semantica.egreso : Semantica.ingreso)
        }) {
            HStack(spacing: 6) {
                Circle().fill(Formato.color(c.tarjeta.color)).frame(width: 10, height: 10)
                Text("\(c.tarjeta.nombre ?? "") · \(c.plazo) cuotas de \(Formato.dinero(c.cuota))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let d = c.deuda { Text("Te la debe \(d.contacto)").font(.caption.weight(.semibold)) }
            ProgressView(value: c.plazo > 0 ? Double(c.pagadas) / Double(c.plazo) : 0)
            Text("\(c.pagadas) de \(c.plazo) pagadas · total \(Formato.dinero(c.total)) · pagado \(Formato.dinero(c.pagado))").font(.caption)
            if let p = c.proxima {
                Text("Próxima: cuota \(p.numero) de \(Formato.dinero(p.monto)), se paga el \(Formato.fechaCorta(p.fechaLimite))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Una compra en cuotas: el plan (total, pagado, lo que debo), quién la debe y cada cuota con su corte.
struct CompraCuotasView: View {
    let id: Int
    @State private var c: CompraCuotas?
    @State private var error: String?
    @State private var editarPlan = false
    @State private var aviso: String?

    var body: some View {
        ScrollView {
            if let c {
                VStack(alignment: .leading, spacing: 12) { contenido(c) }.padding(16)
            } else if let error {
                ErrorConReintento(mensaje: error) { Task { await cargar() } }
            } else {
                ProgressView().padding(.top, 40)
            }
        }
        .background(Semantica.fondo)
        .navigationTitle(c?.descripcion ?? "Compra en cuotas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if c != nil { ToolbarItem(placement: .primaryAction) { Button("Datos del plan") { editarPlan = true } } } }
        .task { await cargar() }
        .refreshable { await cargar() }
        .sheet(isPresented: $editarPlan) { if let c { FormularioPlan(compra: c) { nueva in self.c = nueva; aviso = "Plan actualizado." } } }
        .alert(aviso ?? "", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) { Button("OK") {} }
    }

    @ViewBuilder
    private func contenido(_ c: CompraCuotas) -> some View {
        Seccion("\(c.tarjeta.nombre ?? "") · \(c.plazo) cuotas de \(Formato.dinero(c.cuota))") {
            FilaValor(etiqueta: "Total de la compra", valor: Formato.dinero(c.total))
            FilaValor(etiqueta: "Pagado (\(c.pagadas) de \(c.plazo))", valor: Formato.dinero(c.pagado), color: Semantica.ingreso)
            FilaValor(etiqueta: "Debo", valor: Formato.dinero(c.debo), color: Semantica.egreso, negrita: true)
            if num(c.facturadoPendiente) > 0 { FilaValor(etiqueta: "Ya en el estado de cuenta", valor: Formato.dinero(c.facturadoPendiente)) }
            FilaValor(etiqueta: "Por facturar", valor: Formato.dinero(c.porFacturar))
            if let t = c.termina { FilaValor(etiqueta: "Última cuota se paga el", valor: Formato.fechaCorta(t)) }
            if c.cuotasPrevias > 0 {
                Text("Se registró a medio plan: las primeras \(c.cuotasPrevias) cuotas ya estaban pagadas (\(Formato.dinero(c.pagadoAntes))).").font(.caption).foregroundStyle(.secondary)
            }
            NavigationLink("Ver la tarjeta", value: Ruta.tarjeta(c.tarjeta.id)).font(.subheadline)
        }
        if let d = c.deuda {
            Seccion("Te la debe \(d.contacto)") {
                FilaValor(etiqueta: "Te ha pagado", valor: Formato.dinero(d.pagado), color: Semantica.ingreso)
                FilaValor(etiqueta: "Te debe", valor: Formato.dinero(d.pendiente), negrita: true)
                if num(d.vencido) > 0 { FilaValor(etiqueta: "Ya vencido", valor: Formato.dinero(d.vencido), color: Semantica.egreso) }
                Text("Lo que te pague o adelante no cambia lo que tú le debes a la tarjeta.").font(.caption).foregroundStyle(.secondary)
                NavigationLink("Ver sus cuotas", value: Ruta.contacto(d.contactoId)).font(.subheadline)
            }
        }
        Seccion("Cuotas") {
            if c.cuotasPrevias > 0 {
                FilaValor(etiqueta: "1 a \(c.cuotasPrevias) · antes de registrarla", valor: Formato.dinero(c.pagadoAntes), color: Semantica.ingreso)
            }
            ForEach(c.cuotas ?? [], id: \.numero) { q in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cuota \(q.numero) de \(c.plazo) · \(Formato.dinero(q.monto))").font(.subheadline)
                        Text("Corte \(Formato.fechaCorta(q.fechaCorte)) · se paga el \(Formato.fechaCorta(q.fechaLimite))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    switch q.estado {
                    case "pagada": Insignia(texto: "Pagada", color: Semantica.ingreso)
                    case "facturada": Insignia(texto: "En el estado de cuenta", color: Semantica.aviso)
                    default: Insignia(texto: "Por facturar", color: .secondary)
                    }
                }
            }
        }
    }

    private func cargar() async {
        error = nil
        do {
            let r: Envoltura<CompraCuotas> = try await API.shared.get("/compras-en-cuotas/\(id)")
            c = r.data
        } catch { self.error = error.localizedDescription }
    }
}

/// Datos del plan del banco de una compra registrada a medio plan (no cambian lo que se cobra en la tarjeta).
struct FormularioPlan: View {
    let compra: CompraCuotas
    let alGuardar: (CompraCuotas) -> Void

    @Environment(\.dismiss) private var cerrar
    @State private var previas = ""
    @State private var plazo = ""
    @State private var montoOriginal = ""
    @State private var errores: [String: String] = [:]
    @State private var error: String?
    @State private var guardando = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Cuotas ya pagadas antes", text: $previas).keyboardType(.numberPad); ErrorCampo(texto: errores["cuotas_previas"])
                    TextField("Plazo del banco (cuotas)", text: $plazo).keyboardType(.numberPad); ErrorCampo(texto: errores["plazo_original"])
                    CampoMonto(etiqueta: "Monto original (opcional)", valor: $montoOriginal, error: errores["monto_original"])
                } footer: {
                    Text("Si la registraste a medio plan, anota cuántas cuotas ya se habían pagado y el plazo del banco (en el estado de cuenta, por ejemplo «20/36»). El monto original es el «monto de desembolso»; vacío, se calcula con las cuotas.")
                }
                if let error, errores.isEmpty { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Datos del plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { Task { await guardar() } }.disabled(guardando) }
            }
            .onAppear {
                previas = String(compra.cuotasPrevias)
                plazo = String(compra.plazoOriginal ?? compra.plazo)
                montoOriginal = compra.montoOriginal ?? ""
            }
        }
    }

    private func guardar() async {
        var e: [String: String] = [:]
        if !previas.isEmpty && Int(previas) == nil { e["cuotas_previas"] = "Escribe un número entero." }
        if !plazo.isEmpty && Int(plazo) == nil { e["plazo_original"] = "Escribe un número entero." }
        if !montoOriginal.isEmpty && !Formato.montoValido(montoOriginal) { e["monto_original"] = "Monto positivo con máximo dos decimales." }
        errores = e
        guard e.isEmpty else { return }
        guardando = true
        do {
            let r: Envoltura<CompraCuotas> = try await API.shared.put("/compras-en-cuotas/\(compra.id)/plan",
                                                                    PlanCompraBody(cuotasPrevias: Int(previas) ?? 0, plazoOriginal: Int(plazo), montoOriginal: montoOriginal.isEmpty ? nil : montoOriginal))
            alGuardar(r.data)
            cerrar()
        } catch let f as FallaAPI { errores = f.campos; error = f.mensaje } catch { self.error = error.localizedDescription }
        guardando = false
    }
}
