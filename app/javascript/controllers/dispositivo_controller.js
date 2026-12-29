// app/javascript/controllers/dispositivo_controller.js
import { Controller } from "@hotwired/stimulus"

// Mostra os campos do novo dispositivo só quando essa opção é escolhida
export default class extends Controller {
  static targets = ["escolha", "novo"]
  static values = { novo: String }

  connect() {
    this.alternar()
  }

  alternar() {
    this.novoTarget.classList.toggle("d-none", this.escolhaTarget.value !== this.novoValue)
  }
}
