/* Sample data for the design previews (host pages, gate, overall view). Every name, number and phone here is invented.
   It has the same shape as what the database sends, and goes through the same builder (live.js), so the previews draw
   exactly what the real pages will. Each invitation is one seat with its own code (G3-T10: guest 3 at table 10); a
   booking of several seats is that many invitations under one name, on WhatsApp or on paper cards */
(function(){
  'use strict';
  function rng(seed){return function(){seed|=0;seed=seed+0x6D2B79F5|0;var t=Math.imul(seed^seed>>>15,1|seed);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296;};}
  var R=rng(20261220);
  function pick(a){return a[Math.floor(R()*a.length)];}
  var CONFIRM=window.LIVE.confirm;   /* the page's switch (config.js): with Confirm off, every booked invitation counts as coming */

  /* the hosts and their seats, 180 in all. The family hosts' own seats come out of their 20 */
  var HOSTS=[{key:'mike',name:'Michael',seats:43},{key:'bea',name:'Beatrice',seats:37},{key:'mum',name:'Juliana',role:'Mum',seats:20},
    {key:'dad',name:'Samuel',role:'Dad',seats:20},{key:'joshua',name:'Joshua',seats:20},{key:'isaac',name:'Isaac',seats:20},{key:'benjamin',name:'Benjamin',seats:20}];
  var NAMES=[null,'Azalea','Freesia','Violet','Iris','Sunflower','Tulip','Bougainvillea','Daisy','Gardenia','Camellia',
    'Lavender','Peony','Hibiscus','Frangipani','Dahlia','Magnolia','Rose','Lily','Jasmine','Orchid'];
  /* where each host's guests sit, as in the database: tables run from the front (1 to 4 beside the high table, 17 to
     20 by the entrance); table 7 is shared, 5 is the family table */
  var PLAN=[[1,'dad',8],[1,'mum',1],[2,'mum',9],[3,'mum',9],[4,'mike',9],[5,'dad',3],[5,'mum',1],[5,'benjamin',1],[5,'joshua',2],[5,'isaac',2],[6,'bea',9],[7,'mike',7],[7,'bea',1],[7,'benjamin',1],[8,'dad',9],[9,'bea',9],[10,'mike',9],[11,'mike',9],[12,'bea',9],[13,'benjamin',9],[14,'benjamin',9],[15,'mike',9],[16,'bea',9],[17,'joshua',9],[18,'joshua',9],[19,'isaac',9],[20,'isaac',9]];
  /* the family hosts' own invitations, one seat each: Samuel (Dad) and Juliana (Mum) side by side at table 1 (chairs 1
     and 9), the others at the family table, chairs 3 to 7 (Joshua's and Isaac's wives beside them); 8 and 9 there are
     Juliana's and Samuel's guest chairs */
  var FAMILY=[['mum',9,'you',0,'',1],['dad',1,'you',0,'',1],['joshua',3,'you',4,'Your four children come in with you and take no chair.'],['joshua',4,'wife',0,''],
    ['isaac',5,'you',0,''],['isaac',6,'wife',3,'Michael’s three children come in with your wife and take no chair.'],['benjamin',7,'you',0,'']];
  /* bookings the gate preview points at, by table and first chair: table 11, a family of four on WhatsApp, nobody in
     yet; table 15, three paper cards, one in; table 12, a couple, both in; table 10, Michael's two */
  var PRESET={'11:1':{seats:4,name:'Mensah family'},
    '15:1':{seats:3,name:'Owusu family',paper:true,inn:1,at:'4:05 pm'},
    '12:1':{seats:2,name:'Kwame & Efua Ofori',inn:2,at:'4:12 pm'},
    '10:3':{seats:2,name:'Michael'},
    '4:1':{seats:2,name:'Yaw & Abena Darko',waiting:true}};
  var FIRST=['Ama','Kofi','Akua','Yaw','Efua','Kwame','Abena','Kojo','Esi','Kwesi','Afia','Fiifi','Adjoa','Nii','Naa','Dede','Kweku','Selorm',
    'Elikem','Amma','Ekow','Araba','Kobina','Adwoa','Kwabena','Akosua','Kwaku','Maame','Edem','Delali'];
  var LAST=['Mensah','Boateng','Owusu','Darko','Asante','Quaye','Ofori','Addo','Armah','Tetteh','Ansah','Badu','Amoah','Sarpong','Coleman',
    'Lamptey','Agbeko','Asare','Antwi','Appiah','Nkansah','Opoku','Acheampong','Bonsu','Frimpong','Larbi','Ocansey','Nartey'];
  /* what a host types: a person, a couple or a family, never a group. More than one seat under a single name reads "& family" */
  function nameFor(n){
    if(n===1)return pick(FIRST)+' '+pick(LAST);
    var r=R();
    if(n===2)return r<.4?pick(FIRST)+' & '+pick(FIRST)+' '+pick(LAST):r<.7?'Mr & Mrs '+pick(LAST):pick(FIRST)+' '+pick(LAST);
    return r<.75?pick(LAST)+' family':pick(FIRST)+' '+pick(LAST);   /* the same draws as before, so the sample room is unchanged */
  }
  var used={};
  function phoneFor(){var p;do{p='233'+pick(['20','24','27','54','55','59'])+String(1000000+Math.floor(R()*8999999));}while(used[p]);used[p]=1;return p;}

  var invitations=[],g=1,bk=1;
  function add(v){v.grp=g++;v.seats=1;invitations.push(v);return v;}
  FAMILY.forEach(function(f){add({host:f[0],family:true,own:f[2],kids:f[3],kidsNote:f[4],status:'confirmed',table:f[5]||5,chairs:[f[1]],att:1});});

  /* fill each run of chairs a host has at a table with bookings; some chairs are not invited yet. Tables are filled in
     the order they had before they were numbered from the front, so every sample guest keeps their table */
  [17,18,19,20,13,14,7,16,9,10,11,12,6,15,4,8,3,5,1,2].forEach(function(t){
    var runs=[],c=1;
    if(t===5)runs=[['mum',8,1],['dad',9,1]];
    else if(t===1)runs=[['dad',2,7]];   /* Samuel (Dad)'s guests, beside him and Juliana (Mum) */
    else PLAN.filter(function(p){return p[0]===t;}).forEach(function(p){runs.push([p[1],c,p[2]]);c+=p[2];});
    runs.forEach(function(run){
      var j=0;
      while(j<run[2]){
        var first=run[1]+j,pre=PRESET[t+':'+first],n,status,paper,inn,at;
        if(pre){n=Math.min(pre.seats,run[2]-j);status=CONFIRM&&pre.waiting?'sent':'confirmed';paper=!!pre.paper;inn=pre.inn||0;at=pre.at||null;}
        else if(R()<0.2){j++;continue;}   /* not invited yet */
        else{
          var gap=run[2]-j;for(var d=1;d<gap;d++)if(PRESET[t+':'+(first+d)]){gap=d;break;}   /* never across a booking the preview points at */
          var r=R();n=Math.min(gap,r<.42?1:r<.77?2:r<.92?3:4);
          status=!CONFIRM||R()<.68?'confirmed':'sent';paper=R()<.22;
          /* on the night, some are already in: a whole booking, or part of it */
          var q=R();inn=status!=='confirmed'?0:q<.36?n:q<.44?Math.max(1,n-1):0;at=pick(['3:48 pm','3:55 pm','4:02 pm','4:06 pm','4:09 pm','4:15 pm']);
        }
        var name=window.LIVE.label(pre?pre.name:nameFor(n),n),phone=paper&&R()<.7?'':phoneFor(),booking='b'+(bk++);
        for(var k=0;k<n;k++)add({host:run[0],family:false,booking:booking,paper:paper,name:name,phone:phone,status:status,table:t,chairs:[first+k],
          att:status==='confirmed'?1:null,arrived:k<inn?1:0,arrivedAt:k<inn?at:null});
        j+=n;
      }
    });
  });
  /* row numbers, shuffled so they say nothing, and a link code for each */
  var R2=rng(418),pool=[];
  for(var n2=1001;n2<=1899;n2++)pool.push(n2);
  for(var q2=pool.length-1;q2>0;q2--){var w=Math.floor(R2()*(q2+1)),tmp=pool[q2];pool[q2]=pool[w];pool[w]=tmp;}
  function token(num){var A='0123456789abcdef',x=(num*2654435761)>>>0,s='';for(var i=0;i<12;i++){s+=A[x%16];x=Math.floor(x/16)^(num*40503+i*7919);x>>>=0;}return s;}
  invitations.forEach(function(v){v.num=pool.shift();v.token=token(v.num);});

  var raw={hosts:HOSTS,
    tables:NAMES.slice(1).map(function(n,i){return {num:i+1,name:n,chairs:9};}),
    plan:PLAN.map(function(p){return {table:p[0],host:p[1],chairs:p[2]};}),
    invitations:invitations,confirm:CONFIRM,at:null};
  var D=window.LIVE.build(raw);
  D.link=function(num){return 'https://mashiteye.github.io/mibea26-dinner/?i='+token(num);};
  D.token=token;
  window.DEMO=D;
})();
