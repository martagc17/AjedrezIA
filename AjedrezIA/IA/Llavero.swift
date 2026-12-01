import Foundation
import Security
import CloudKit

/// Claves de API en el llavero de iCloud: se sincronizan cifradas entre los dispositivos
/// que tengan activado «Llavero de iCloud».
enum Llavero {
    private static let servicio = "com.marta.ajedrezia.ia"
    /// Cambia cada vez que se guarda algo, para que las vistas se actualicen.
    static let claveRevision = "ia.revision"

    private static func base(_ cuenta: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servicio,
            kSecAttrAccount as String: cuenta,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    static func leer(_ cuenta: String) -> String? {
        var consulta = base(cuenta)
        consulta[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        consulta[kSecReturnData as String] = true
        consulta[kSecMatchLimit as String] = kSecMatchLimitOne
        var resultado: AnyObject?
        guard SecItemCopyMatching(consulta as CFDictionary, &resultado) == errSecSuccess,
              let datos = resultado as? Data,
              let valor = String(data: datos, encoding: .utf8) else { return nil }
        return valor
    }

    /// Guarda la clave (vacía = borrarla). Devuelve true si ha cambiado.
    @discardableResult
    static func guardar(_ valor: String, cuenta: String, fecha: Date = .now) -> Bool {
        let limpio = valor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard limpio != (leer(cuenta) ?? "") else { return false }
        var borrar = base(cuenta)
        borrar[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        SecItemDelete(borrar as CFDictionary)
        if !limpio.isEmpty {
            var nuevo = base(cuenta)
            nuevo[kSecValueData as String] = Data(limpio.utf8)
            nuevo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            #if os(tvOS)
            // El Apple TV no tiene llavero de iCloud: un elemento sincronizable no se guarda.
            // Allí la clave se guarda solo en el llavero local (llega por CloudKit).
            let sincronizable = false
            #else
            let sincronizable = true
            #endif
            nuevo[kSecAttrSynchronizable as String] = sincronizable ? kCFBooleanTrue : kCFBooleanFalse
            var estado = SecItemAdd(nuevo as CFDictionary, nil)
            if estado != errSecSuccess, sincronizable {
                // Sin llavero de iCloud activado: al menos que quede en este dispositivo.
                nuevo[kSecAttrSynchronizable as String] = kCFBooleanFalse
                estado = SecItemAdd(nuevo as CFDictionary, nil)
            }
            if estado != errSecSuccess { print("Llavero: no se pudo guardar \(cuenta) (\(estado))") }
        }
        UserDefaults.standard.set(fecha, forKey: "fecha.\(cuenta)")
        avisarCambio()
        return true
    }

    static func fecha(_ cuenta: String) -> Date? {
        UserDefaults.standard.object(forKey: "fecha.\(cuenta)") as? Date
    }

    static func avisarCambio() {
        DispatchQueue.main.async {
            let d = UserDefaults.standard
            d.set(d.integer(forKey: claveRevision) + 1, forKey: claveRevision)
        }
    }
}

/// Copia de las claves en la base de datos privada de iCloud (CloudKit), con los campos
/// cifrados de extremo a extremo. Sirve para el Apple TV, que no tiene llavero de iCloud,
/// y como respaldo si el llavero tarda en sincronizar.
actor SincroClaves {
    static let compartido = SincroClaves()
    static let contenedor = "iCloud.com.marta.ajedrezia"

    private(set) var estado = String(localized: "Sin comprobar")
    private lazy var base = CKContainer(identifier: SincroClaves.contenedor).privateCloudDatabase

    private func idRegistro(_ cuenta: String) -> CKRecord.ID { CKRecord.ID(recordName: cuenta) }

    func subir(cuenta: String, valor: String) async {
        let limpio = valor.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if limpio.isEmpty {
                _ = try? await base.deleteRecord(withID: idRegistro(cuenta))
            } else {
                let registro: CKRecord
                if let existente = try? await base.record(for: idRegistro(cuenta)) {
                    registro = existente
                } else {
                    registro = CKRecord(recordType: "ClaveIA", recordID: idRegistro(cuenta))
                }
                registro.encryptedValues["valor"] = limpio
                _ = try await base.modifyRecords(saving: [registro], deleting: [], savePolicy: .changedKeys)
            }
            estado = String(localized: "Sincronizado con iCloud")
        } catch {
            estado = "iCloud: \(error.localizedDescription)"
        }
    }

    /// Trae de iCloud las claves que falten aquí (o que sean más recientes) y sube las que solo estén aquí.
    func sincronizar() async {
        do {
            let estadoCuenta = try await CKContainer(identifier: SincroClaves.contenedor).accountStatus()
            guard estadoCuenta == .available else {
                estado = String(localized: "No hay sesión de iCloud en este dispositivo")
                return
            }
            for p in ProveedorIA.allCases where p.necesitaClave {
                let local = Llavero.leer(p.cuenta) ?? ""
                let remoto = try? await base.record(for: idRegistro(p.cuenta))
                let valorRemoto = remoto?.encryptedValues["valor"] as? String ?? ""
                if valorRemoto == local { continue }
                if local.isEmpty, !valorRemoto.isEmpty {
                    Llavero.guardar(valorRemoto, cuenta: p.cuenta, fecha: remoto?.modificationDate ?? .now)
                } else if !local.isEmpty, valorRemoto.isEmpty {
                    await subir(cuenta: p.cuenta, valor: local)
                } else {
                    let fechaLocal = Llavero.fecha(p.cuenta) ?? .distantPast
                    let fechaRemota = remoto?.modificationDate ?? .distantPast
                    if fechaRemota > fechaLocal {
                        Llavero.guardar(valorRemoto, cuenta: p.cuenta, fecha: fechaRemota)
                    } else {
                        await subir(cuenta: p.cuenta, valor: local)
                    }
                }
            }
            estado = String(localized: "Sincronizado con iCloud")
        } catch {
            estado = "iCloud: \(error.localizedDescription)"
        }
    }

    func textoEstado() -> String { estado }
}
