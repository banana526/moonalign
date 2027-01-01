// Runs against the generated local file in an isolated, offline browser.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {pathToFileURL}=require('node:url');

async function test(){
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME_PATH});
  try{
    const page=await browser.newPage({offline:true,acceptDownloads:true});
    page.setDefaultTimeout(5000);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())});
    await page.goto(pathToFileURL('_build/MoonAlign.html').href);
    const txt=id=>page.locator('#'+id).textContent();
    assert.equal(await txt('hits'),'4 / 6');
    await page.selectOption('#filter','fail');
    assert.equal(await page.locator('tbody tr').count(),2);
    assert.match(await txt('note'),/超过容差/);
    await page.locator('tbody tr').last().press('Enter');
    assert.match(await txt('note'),/没有这个组/);
    await page.selectOption('#example',{index:1});
    assert.equal(await txt('hits'),'4 / 5');
    await page.check('#exact');
    assert.equal(await txt('hits'),'5 / 5');
    await page.selectOption('#example',{index:2});
    assert.equal(await page.locator('tbody tr').nth(1).locator('td').nth(2).textContent(),'1');
    await page.selectOption('#mode','next');
    assert.equal(await page.locator('tbody tr').nth(1).locator('td').nth(2).textContent(),'3');
    const load=async (side,body)=>{
      const chooser=page.waitForEvent('filechooser');
      await page.click('[data-for="'+side+'"]');
      await (await chooser).setFiles({name:'test.csv',mimeType:'text/csv',buffer:Buffer.from(body)});
      await page.waitForFunction(([side,body])=>document.getElementById(side).value===body,[side,body]);
    };
    await load('left','time,group\n-9223372036854775808,"A,B"');
    await load('right','time,group,value\n9223372036854775807,"A,B",<b>literal</b>');
    await page.fill('#limit','18446744073709551615');
    assert.equal(await page.locator('#download').isDisabled(),true);
    await page.click('#go');
    assert.equal(await txt('p95'),'18446744073709551615');
    assert.equal(await page.locator('tbody b').count(),0);
    const downloading=page.waitForEvent('download');
    await page.click('#download');
    const dl=await downloading;
    const out=JSON.parse(fs.readFileSync(await dl.path(),'utf8'));
    assert.equal(out.events[0].time,'-9223372036854775808');
    assert.equal(out.events[0].gap,'18446744073709551615');
    assert.equal(out.readings[out.events[0].candidate].value,'<b>literal</b>');
    await page.fill('#left','9007199254740992,g\n9007199254740993,g');
    await page.fill('#right','9007199254740992,g,old\n9007199254740993,g,first\n9007199254740993,g,second');
    await page.fill('#limit','');
    await page.selectOption('#mode','past');
    await page.check('#exact');
    await page.click('#go');
    assert.equal(await txt('hits'),'2 / 2');
    const adjacentDownload=page.waitForEvent('download');
    await page.click('#download');
    const adjacent=JSON.parse(fs.readFileSync(await (await adjacentDownload).path(),'utf8'));
    assert.deepEqual(adjacent.events.map(e=>[e.time,e.status,e.candidate,e.observed,e.gap]),[
      ['9007199254740992','ok',0,'9007199254740992','0'],
      ['9007199254740993','ok',2,'9007199254740993','0']
    ]);
    assert.deepEqual(adjacent.readings.map(r=>[r.group,r.time,r.value]),[
      ['g','9007199254740992','old'],
      ['g','9007199254740993','first'],
      ['g','9007199254740993','second']
    ]);
    assert.equal(await txt('rate'),'100%');
    assert.match(await txt('late'),/^0\.00%/);
    assert.match(await txt('missing'),/^0\.00%/);
    assert.equal(await txt('p50'),'0');
    const csvDownload=page.waitForEvent('download');
    await page.click('#downloadCsv');
    const csv=fs.readFileSync(await (await csvDownload).path(),'utf8');
    assert.equal(csv.charCodeAt(0),0xFEFF);
    // JSON keeps the complete input. CSV has only one selected reading per event.
    assert.deepEqual(csv.trimEnd().split('\r\n').slice(1),[
      '"9007199254740992","g","0","9007199254740992","0","old","已匹配"',
      '"9007199254740993","g","2","9007199254740993","0","second","已匹配"'
    ]);
    await page.fill('#left','1,a\n2,=cmd');
    await page.fill('#right','1,a,=SUM(A1:A9)\n2,=cmd,ok');
    await page.click('#go');
    const csvFormula=page.waitForEvent('download');
    await page.click('#downloadCsv');
    const formulaCsv=fs.readFileSync(await (await csvFormula).path(),'utf8');
    assert.ok(formulaCsv.includes("'=SUM(A1:A9)")&&formulaCsv.includes("'=cmd"));
    assert.match(await page.locator('.legend').textContent(),/未来读数/);
    await page.fill('#right','1,a,10\nx,a,20');
    await page.click('#go');
    assert.match(await txt('err'),/第 2 行/);
    assert.equal(await page.locator('tbody tr').count(),0);
    await page.click('#reset');
    await page.fill('#left',Array.from({length:51},(_,i)=>i+',光谱').join('\n'));
    await page.click('#go');
    await page.click('#next');
    assert.equal(await page.locator('tbody tr').count(),1);
    await page.click('#prev');
    assert.equal(await page.locator('tbody tr').count(),50);
    await page.setViewportSize({width:375,height:800});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    for(const term of ['MIT License','Apache License','NOTICE ---','International Digital Economy Academy']){
      assert.ok((await page.locator('footer pre').textContent()).includes(term));
    }
    assert.deepEqual(errors,[]);
    console.log('Offline browser: examples, modes, CSV import, BigInt, literal text, JSON/CSV export, formula guard, invalid rows, pagination, mobile layout, licenses passed.');
  }finally{await browser.close()}
}
test().catch(e=>{console.error(e);process.exitCode=1});
