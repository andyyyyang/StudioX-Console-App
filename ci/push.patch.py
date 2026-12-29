p='StudioXConsole/App/AppModel.swift'; s=open(p,encoding='utf-8').read()
a='''            await push.refresh()
            await briefing.refresh(sites: sites)
        } catch APIError.unauthorized'''
assert s.count(a)==1
open(p,'w',encoding='utf-8').write(s.replace(a,'''            Task { await push.refresh() }
            await briefing.refresh(sites: sites)
        } catch APIError.unauthorized'''))
