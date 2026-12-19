function tccsPublicados(sb) {
  return sb.from("curso_tarefas").select("id, titulo, so_exame")
    .eq("publicado", true).ilike("titulo", "TCC%");
}

function notasDeTcc(tarefas, envios, emExame) {
  const porTarefa = new Map(envios.map(envio => [envio.tarefa_id, envio]));
  return tarefas.filter(tarefa => !tarefa.so_exame || emExame || porTarefa.has(tarefa.id))
    .map(tarefa => {
      const envio = porTarefa.get(tarefa.id);
      return {
        titulo: tarefa.titulo,
        status: envio?.status,
        nota: envio?.nota,
        notaFinal: envio?.status === "aprovado" ? envio.nota : null
      };
    });
}

function mediaCurso(notas) {
  const valores = notas.filter(nota => nota != null && nota !== "").map(Number).filter(Number.isFinite);
  return {
    valor: valores.length ? valores.reduce((total, nota) => total + nota, 0) / valores.length : null,
    completa: valores.length > 0 && valores.length === notas.length
  };
}
