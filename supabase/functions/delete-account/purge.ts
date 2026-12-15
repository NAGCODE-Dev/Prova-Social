export type PurgeUserOptions = {
  supabaseUrl: string;
  serviceKey: string;
  fetchImpl?: typeof fetch;
};

// Exclui o usuário no Auth com a service role. No Postgres, auth.users →
// profiles é ON DELETE CASCADE, então a mesma transação remove os dados com
// FK cascade e anonimiza (ON DELETE SET NULL) comentários/denúncias que devem
// permanecer. Enumerar tabelas no Edge Function duplicava essas regras e
// apagava conteúdo que o schema mandava preservar, além de deixar exclusões
// parciais quando uma chamada falhava.
export function createPurgeUser({
  supabaseUrl,
  serviceKey,
  fetchImpl = fetch,
}: PurgeUserOptions): (userId: string) => Promise<void> {
  return async (userId: string): Promise<void> => {
    if (!supabaseUrl || !serviceKey) {
      throw new Error('service_not_configured');
    }
    const base = supabaseUrl.replace(/\/$/, '');
    const response = await fetchImpl(
      `${base}/auth/v1/admin/users/${encodeURIComponent(userId)}`,
      {
        method: 'DELETE',
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
        },
      },
    );
    if (!response.ok) {
      throw new Error(`delete auth user failed with ${response.status}`);
    }
  };
}
