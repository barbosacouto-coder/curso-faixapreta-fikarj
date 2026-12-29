// Curso de Formação de Faixas Pretas (id fixo no banco). É o padrão quando o curso não é informado.
const CURSO_FAIXAS = "00000000-0000-4000-8000-000000000001";

// Aula ou avaliação pertence ao curso pelo módulo; sem módulo, é de Faixas Pretas (mesma regra do banco).
// A consulta precisa trazer modulo_id e curso_modulos(curso_id).
function doCurso(item, cursoId) {
  return item.modulo_id ? item.curso_modulos?.curso_id === cursoId : cursoId === CURSO_FAIXAS;
}

function tccsPublicados(sb, cursoId = CURSO_FAIXAS) {
  return sb.from("curso_tarefas").select("id, titulo, so_exame")
    .eq("publicado", true).eq("curso_id", cursoId).ilike("titulo", "TCC%");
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
