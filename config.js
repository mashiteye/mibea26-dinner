/* Where the invitations live. The key is Supabase's publishable key: it is meant to sit in a web page, and it can
   only call the dinner's functions, which each check the secret code in the link. Empty values mean design preview */
window.DINNER_CONFIG={url:'https://goldkijuosgmjiivzazg.supabase.co',key:'sb_publishable_e9M_3OLiIgUnt2Gb6UN1xA_Ot6WY99c',
  /* Confirm. false: a booked invitation counts as coming, and its page shows the code with no Confirm button; a guest
     who can't come tells their host, who cancels it or gives the seat to someone else. true: guests confirm on their
     page first. The database has the same switch (settings.confirm): keep the two the same */
  confirm:false};
