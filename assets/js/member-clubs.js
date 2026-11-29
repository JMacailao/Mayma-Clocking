// Members in several clubs: their member records in the clubs that are On, and
// race names labelled with the club when races come from more than one club.
import { supabase } from './shared.js';

// The member's records in every club switched On (falls back to the first club
// before member-clubs.sql is installed). Empty when every club is Off.
export async function myMemberIds(identity) {
  try {
    const { data, error } = await supabase.rpc('current_member_ids');
    if (!error && Array.isArray(data)) return data.map(Number);
  } catch { /* older database */ }
  return identity?.profile?.member_id ? [identity.profile.member_id] : [];
}

// "Batangas Derby" → "Batangas Derby · Lipa Club" when the list has races of several clubs.
export async function labelRacesWithClub(races) {
  const clubIds = [...new Set((races || []).map(r => r.club_id).filter(Boolean))];
  if (clubIds.length < 2) return races;
  try {
    const { data } = await supabase.from('clubs').select('id,name').in('id', clubIds);
    const names = new Map((data || []).map(c => [c.id, c.name]));
    races.forEach(r => { if (names.get(r.club_id) && !String(r.name).includes(' · ' + names.get(r.club_id))) r.name = `${r.name} · ${names.get(r.club_id)}`; });
  } catch { /* names stay as they are */ }
  return races;
}
